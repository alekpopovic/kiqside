import copy, json, pathlib, shutil, subprocess, sys, tempfile, unittest
BASE=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(BASE/'tools'))
from compare import compare
class Analyzer(unittest.TestCase):
    def setUp(self):
        self.rows=[json.loads(l) for l in (BASE/'examples/synthetic.jsonl').read_text().splitlines()]
    def test_fixture_is_ineligible(self):
        result=compare(self.rows)
        self.assertFalse(result['candidate_for_review'])
        self.assertEqual(result['pairs'],12)
        self.assertAlmostEqual(result['paired_ratio_95pct']['throughput']['median'],1.2)
    def test_reject_bad_metadata(self):
        for k,v in [('pool',2),('seed','bad'),('workers',1),('lost',1),('duplicate_effects',1),('elapsed_s',0),('committed',999),('config_sha256','c'*64),('revision','other')]:
            data=copy.deepcopy(self.rows)
            data[0][k]=v
            with self.subTest(k=k),self.assertRaises(ValueError): compare(data)
    def test_reject_unpaired(self):
        for data in [self.rows[:-1],self.rows+self.rows[:1],[],self.rows[::2]]:
            with self.assertRaises(ValueError):compare(data)
    def test_sample_size_and_tail(self):
        for r in self.rows:
            if r['engine']=='kiqside':r['p99_ms']=150
        result=compare(self.rows[:8])
        self.assertFalse(result['checks']['paired_runs'])
        self.assertFalse(result['checks']['p99'])
    def test_paced(self):
        for r in self.rows:r['offered_rps']=100
        self.assertTrue(compare(self.rows[:4])['checks']['p95'])
class Pack(unittest.TestCase):
    def setUp(self):
        self.d=tempfile.TemporaryDirectory()
        self.addCleanup(self.d.cleanup)
        self.p=pathlib.Path(self.d.name)/'copy'
        shutil.copytree(BASE,self.p,ignore=shutil.ignore_patterns('work','__pycache__'))
        (self.p/'progress.json').write_text(json.dumps({'pack':json.loads((self.p/'plan.json').read_text())['pack'],'items':{}}))
        self.tasks=json.loads((self.p/'plan.json').read_text())['tasks']
    def call(self,*args,fail=False):
        result=subprocess.run([sys.executable,str(self.p/'kiq.py'),*args],capture_output=True,text=True)
        self.assertEqual(result.returncode!=0,fail,result.stderr+result.stdout)
        return result.stdout
    def test_complete_graph(self):
        ids=set()
        for t in self.tasks:
            self.assertTrue(set(t['deps'])<=ids)
            self.assertTrue(t['paths'])
            self.assertIn(t['title'],(self.p/t['prompt']).read_text())
            self.assertIn(t['action'],(self.p/t['prompt']).read_text())
            ids.add(t['id'])
        self.assertEqual(len(ids),76)
        self.assertIn('K001',self.call('next'))
        self.assertIn('K076',self.call('prompt','K076'))
    def accept(self,i):
        self.call('start',i)
        path=self.p/'work/drafts'/(i+'.json')
        data=json.loads(path.read_text())
        data.update(accepted=True,revision='a'*40,summary='test only',reviewer='test',remaining_risks='fixture',checks=[dict(command='test',observed='ok')],artifacts=['fixture'])
        path.write_text(json.dumps(data))
        self.call('done',i)
    def test_transitions(self):
        self.call('start','K002',fail=True)
        self.call('start','K001')
        self.call('done','K001',fail=True)
        self.call('block','K001','--reason','no lab')
        self.call('next',fail=True)
        self.call('unblock','K001')
        self.accept('K001')
        self.assertIn('K002',self.call('next'))
        self.assertIn('K002',self.call('status'))
    def test_reset_impact(self):
        self.accept('K001')
        self.accept('K002')
        self.call('start','K003')
        args=['reopen','K001','--reason','drift']
        self.assertIn('K003',self.call(*args))
        self.assertIn('K003',self.call('next'))
        self.call(*args,'--confirm')
        self.assertIn('K001',self.call('next'))
        self.assertEqual(len(list((self.p/'work/archive').glob('*/before.json'))),1)
    def test_refuse_operator_tasks(self):
        for i in ('K021','K022','K026','K032','K073','K076'):
            self.call('run',i,'--execute',fail=True)
    def test_board_escaping(self):
        marker='</script><x>'
        self.call('block','K001','--reason',marker)
        self.assertNotIn(marker,(self.p/'work/Kiqside-Board.html').read_text())
        self.assertNotIn(marker,(self.p/'progress.json').read_text())
        self.assertEqual((self.p/'Kiqside-Board.html').read_bytes(),(BASE/'Kiqside-Board.html').read_bytes())
    def test_evidence_corruption(self):
        self.accept('K001')
        next((self.p/'work/accepted/K001').glob('*.json')).write_text('{}')
        self.call('status',fail=True)
    def test_frozen_mode_and_sha(self):
        sys.path.insert(0,str(BASE))
        from kiq import check_headers
        sha='b'*40
        log=self.p/'volume.log'
        log.write_text('Revision '+sha+' · volume\n')
        check_headers([log],sha)
        with self.assertRaises(ValueError):check_headers([log],'a'*40)
        log.write_text('Revision '+sha+' · stress\n')
        with self.assertRaises(ValueError):check_headers([log],sha)
    def test_fresh_checkout_resume(self):
        self.accept('K001')
        self.call('start','K002')
        shutil.rmtree(self.p/'work')
        self.assertIn('active',self.call('next'))
        self.assertIn('K002',self.call('next'))
        self.accept('K002')
        self.assertIn('K003',self.call('next'))
        self.call('block','K003','--reason','private log detail')
        self.assertNotIn('private log detail',(self.p/'progress.json').read_text())
        shutil.rmtree(self.p/'work')
        self.assertIn('K003',self.call('status'))
        self.call('unblock','K003')
        self.assertIn('K003',self.call('next'))
    def test_in_repo_resume(self):
        root=self.p.parent
        self.p=self.p.rename(root/'codex')
        (root/'lib').mkdir()
        (root/'lib/kiqside.ex').write_text('')
        (root/'mix.exs').write_text('Kiqside.MixProject')
        def git(*args):
            return subprocess.check_output(['git','-C',str(root),*args],text=True)
        git('init','-q')
        git('add','.')
        git('-c','user.name=Test','-c','user.email=test@example.invalid','commit','-qm','Fixture')
        self.assertIn('Repository:',self.call('doctor'))
        self.assertIn('Preview',self.call('run'))
        self.call('start','K001')
        self.call('board')
        self.assertEqual(git('status','--porcelain').strip(),'M codex/progress.json')
        self.assertTrue((self.p/'work/Kiqside-Board.html').exists())
    def test_clean_preview(self):
        r=self.p.parent/'kiqside'
        (r/'lib').mkdir(parents=True)
        (r/'lib/kiqside.ex').write_text('')
        (r/'mix.exs').write_text('Kiqside.MixProject')
        subprocess.run(['git','init','-q',str(r)],check=True)
        self.assertIn('Preview',self.call('run','K001','--repo',str(r)))
        self.call('run','K001','--repo',str(r),'--execute',fail=True)
        self.assertFalse((self.p/'work').exists())
if __name__=='__main__':unittest.main()

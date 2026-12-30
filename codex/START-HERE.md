# Kiqside · Nastavak razvoja od P0 do P2

Paket 1.0.0 · 30. decembar 2026. · [alekpopovic/kiqside](https://github.com/alekpopovic/kiqside) · početna revizija [8d6f0b8](https://github.com/alekpopovic/kiqside/commit/8d6f0b80edd268546dc3f839d28f72c38d033ec7)

**Prvi zadatak je K001.** U pitanju je plan implementacije za postojeći projekat. Svih 76 zadataka kreće bez oznake da je posao završen. Promptovi i tehnički ugovori su na engleskom, a uputstva, tabla i zahtevani izveštaj na srpskom. Sve ciljne verzije posle 8.0 i brojevi u kriterijumima performansi su predlozi za planiranje.

## 1. Prvo pokretanje

Otvori repozitorijum `alekpopovic/kiqside` u Codexu i napiši sledeće.

> Nastavi sledeći Kiqside prompt po AGENTS.md. Izvrši zadatak, proveri rezultat i ažuriraj napredak.

Codex čita `progress.json` i nastavlja aktivni lokalni zadatak ili bira prvi spreman. Evidencija prelazi u drugi checkout kada je sačuvaš u Gitu sa odgovarajućim izmenama. Detaljni dokazi ostaju lokalni. Proveri da koristiš granu u kojoj je sačuvan poslednji napredak.

Za rad iz terminala potrebni su Python 3.10+ na Linuxu ili macOS-u i Git. Za opcioni izvršni režim potreban je podešen Codex CLI. Sledeće komande počinju iz korena repozitorijuma i prelaze u direktorijum `codex/`.

```bash
cd codex
python3 kiq.py verify
python3 kiq.py doctor
python3 kiq.py next
python3 kiq.py prompt
```

Komanda `prompt` prikazuje zadatak, zajednička pravila i tehničko poglavlje. Za ručni rad izaberi konkretan zadatak komandom `python3 kiq.py start K001`. Za zasebno pokretanje kroz Codex CLI iz terminala koristi ove komande.

```bash
python3 kiq.py run
python3 kiq.py run --execute
```

Prva komanda prikazuje šta bi bilo pokrenuto. Druga šalje samo jedan spreman lokalni zadatak Codex-u u režimu workspace-write i pravi nacrt za proveru. Zahteva čist Git checkout izuzev evidencije napretka. Koristi već izabrani model i dodeljeni nivo high ili xhigh. Ako model nema xhigh, dodaj `--effort high`. Runner ne pokreće naredni prompt samostalno. Nema automatske objave, slanja na GitHub ili naručivanja infrastrukture. Za privatni kod koristi odobreno okruženje.

## 2. Redosled i odluke

| Prioritet | Zadaci | Predlog izdanja | Glavni ishod |
|---|---|---|---|
| P0 | K001–K010 | 8.0 | Stabilnost, trke, oporavak, kompatibilnost i završetak RC5 |
| P0 | K011–K015 | 8.0 | Direktan Ecto.Multi upis u istu PostgreSQL transakciju |
| P0 | K016–K023 | 8.0 | Odvojena poređenja sa Oban OSS i licenciranim Pro |
| P0 | K024–K032 | 8.0 | Provera objave, 10M, 100M, 72h, sedam dana i Hex |
| P1 | K033–K045 | 8.1 | Udaljeni workeri za Python, Go, Ruby i TypeScript |
| P1 | K046–K052 | 8.2 | Dinamički tenanti, kvote i raspodela kapaciteta |
| P1 | K053–K058 | 8.3 | Skaliranje prema stvarnom opterećenju i HPA |
| P1 | K059–K063 | 8.4 | Kontrolisano ponavljanje koraka, kompenzacije i odobrenja |
| P2 | K064–K073 | 9.0 | Jedan aktivni region po tenantu, oporavak i povratak |
| P2 | K074–K076 | 9.0 | Migracija, zasebne odluke o izdanju i poređenju |

K001 i K002 otključavaju početne grane. Redosled u [indeksu](INDEX.md) je preporučen. Stvarne preduslove primenjuje `plan.json`. K022 i K076 zahtevaju legalno dostupan Pro. Bez njega se nastavlja rad na ostalim granama. K026–K032 idu na odvojeni zamrznuti commit. Razvoj P1 i P2 može da se nastavi na drugim granama dok traju testovi. Svaka nova stabilna verzija mora zasebno da prođe isti postupak.

## 3. Potvrda i nastavak

Posle provere izmena upiši podatke u `work/drafts/K001.json`. Za zadatke bez izmene izvornog koda navedi provereni HEAD. Ako promene još nisu u commitu, navedi polazni HEAD i zabeleži koje si izmene testirao. Potrebni su puna revizija od 40 heksadecimalnih znakova, sažetak, komande i zapažanja, putanje do dokaza, preostali rizik, ime osobe koja je proverila i `accepted` postavljeno na `true`. Za K001 dokaz može biti lokalni izveštaj o razlikama. Ne prihvataj neizvršene provere. Alat proverava strukturu i kontrolne sume, dok tačnost nalaza proverava osoba koja prihvata zadatak.

```bash
python3 kiq.py done K001
python3 kiq.py status
python3 kiq.py next
python3 kiq.py status --priority P1 --all
```

`next` prvo vraća aktivni lokalni zadatak, zatim prvi spreman lokalni zadatak. `status` prikazuje i operaterske zadatke. Za blokadu koristi `python3 kiq.py block K022 --reason "Čeka se licencirano okruženje"` kada je zadatak dostupan. Posle otklanjanja prepreke koristi `python3 kiq.py unblock K022`. Za poništavanje prihvaćenog koraka pokreni `python3 kiq.py reopen K003 --reason "Promena protokola"`. Pregledaj pogođene zadatke i dodaj `--confirm` samo ako želiš da arhiviraš prethodne dokaze i ponovo otvoriš zavisne zadatke.

Za ručni zadatak pokreni `start` sa njegovim ID-jem i koristi `prompt` kao uputstvo. Zadatke tipa lab, licensed, review i release alat nikada ne šalje u automatsko izvršavanje. Za potvrdu K026 dodaj `--repo /apsolutna/putanja/do/kiqside-release`, a za K027–K032 dodaj i `--logs /apsolutna/putanja/do/dokaza`. Koristi zaista testiran, čist release checkout. Alat poziva postojeći parser iz tog repozitorijuma i poredi kontrolne sume logova. [Postupak izdavanja](docs/04-release.md) sadrži sve faze.

Lokalna tabla `work/Kiqside-Board.html` se regeneriše posle promene statusa. Otvori je ponovo ili osveži stranicu. Ručno osvežavanje je `python3 kiq.py board`. `Kiqside-Board.html` u Gitu je originalni početni snimak. Sačuvaj direktorijum `work/` uz rezervnu kopiju. Izbegavaj tajne u razlozima blokade jer su vidljivi u tabli.

## 4. Dodatni materijali

- [Svi promptovi](ALL-PROMPTS.md), [backlog za uvoz](backlog.csv), [izvori](docs/SOURCES.md) i [GitHub mapa](docs/REPO-MAP.md).
- [Protokol za poređenje](docs/03-benchmark.md) i [odluka](templates/decision.md). Pokreni `python3 tools/compare.py examples/synthetic.jsonl` za proveru alata na simuliranim podacima.
- [Ugovor za udaljene workere](docs/05-remote.md), [18 test scenarija](specs/remote-cases.json) i [10 provera oporavka](specs/dr-cases.csv).
- `python3 -B -m unittest discover -s tests -v` proverava alate paketa bez pristupa internetu. `verify` proverava nepromenljive fajlove i prihvaćenu evidenciju. `progress.json` i privatni direktorijum `work/` izuzeti su iz manifesta.

Za ocenu prednosti nad Oban Pro koristi stvarne, ponovljive rezultate na istom PostgreSQL okruženju. Nedostupna licenca, neusaglašena podešavanja ili sintetički podaci daju status bez potvrde. Ne prenosi rezultate sa Redis testa na PostgreSQL.

Ako imaš Node.js, pokreni i `node tests/board.cjs` iz direktorijuma paketa. Test proverava pretragu, filtere, navigaciju i kopiranje svih promptova uz simulirani DOM. Izgled u konkretnom pregledaču proverava se zasebno.

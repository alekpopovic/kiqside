(() => {
  const form = document.querySelector('form[action="/login"]');
  const bytes = s => Uint8Array.from(atob(s.replaceAll('-', '+').replaceAll('_','/')), c=>c.charCodeAt(0));
  const encode = data => btoa(String.fromCharCode(...new Uint8Array(data))).replaceAll('+','-').replaceAll('/','_').replace(/=+$/,'');
  async function post(path,values) {
    const res = await fetch('/passkeys/'+path, {method:'POST',body:new URLSearchParams(values),
      headers:{'x-csrf-token':form.elements._csrf_token.value}});
    if(!res.ok) throw Error();
    return res.json();
  }
  for (const button of document.querySelectorAll('[data-passkey]')) {
    button.onclick = async () => {
      const kind = button.dataset.passkey;
      const enroll = kind === 'register';
      if(enroll && (!form.reportValidity() || !confirm(kiqsideLabel('Replace the passkey for this managed account?')))) return;
      button.disabled = true;
      try {
        const params = enroll ? Object.fromEntries(new FormData(form)) : {};
        const options = await post('challenge',{...params,kind});
        const challenge = bytes(options.challenge);
        const credential = enroll ? await navigator.credentials.create({publicKey:{
          challenge, rp:{name:'Kiqside',id:options.rp},
          user:{id:bytes(options.user),name:params.username,displayName:params.username},
          pubKeyCredParams:[{type:'public-key',alg:-7}],timeout:85000,
          authenticatorSelection:{residentKey:'required',userVerification:'required'}
        }}) : await navigator.credentials.get({publicKey:{challenge,rpId:options.rp,userVerification:'required',timeout:85000}});
        const response = credential.response;
        await post('finish',{client:encode(response.clientDataJSON),...(enroll ?
          {object:encode(response.attestationObject)} :
          {id:encode(credential.rawId),data:encode(response.authenticatorData),user:encode(response.userHandle),signature:encode(response.signature)})});
        location.replace('/');
      } catch { document.querySelector('[role=alert]').textContent = kiqsideLabel('Passkey operation failed or cancelled.'); }
      finally { button.disabled=false; }
    };
  }
})();

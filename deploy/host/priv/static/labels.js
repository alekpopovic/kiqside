const kiqsideLabel = (() => {
  const labels = {
    "Move selected jobs to the front of ": [
      "Premestiti izabrane poslove na početak reda ",
      "Premjestiti odabrane poslove na početak reda "
    ],
    "Go to page or filter history": [
      "Otvori stranicu ili filtriraj istoriju",
      "Otvori stranicu ili filtriraj povijest"
    ],
    "Page, queue:default, job ID…": [
      "Stranica, queue:default, ID posla…"
    ],
    "Filter history · ": [
      "Filtriraj istoriju · ",
      "Filtriraj povijest · "
    ],
    "Keep at least one metric visible": [
      "Ostavite bar jednu metriku vidljivu",
      "Ostavite barem jednu metriku vidljivu"
    ],
    "Layout saved on this browser": [
      "Raspored je sačuvan u pregledaču",
      "Raspored je spremljen u pregledniku"
    ],
    "Filter saved on this browser": [
      "Filter je sačuvan u pregledaču",
      "Filtar je spremljen u pregledniku"
    ],
    "Saved filter removed": [
      "Sačuvani filter je uklonjen",
      "Spremljeni filtar je uklonjen"
    ],
    "No saved filter": [
      "Nema sačuvanog filtera",
      "Nema spremljenog filtra"
    ],
    "Filter loaded": [
      "Filter je učitan",
      "Filtar je učitan"
    ],
    "Browser storage unavailable": [
      "Skladište pregledača nije dostupno",
      "Pohrana preglednika nije dostupna"
    ],
    "Disable desktop alerts": [
      "Isključi obaveštenja na radnoj površini",
      "Isključi obavijesti na radnoj površini"
    ],
    "Enable desktop alerts": [
      "Uključi obaveštenja na radnoj površini",
      "Uključi obavijesti na radnoj površini"
    ],
    "Dead jobs increased to ": [
      "Broj trajno neuspešnih poslova je porastao na ",
      "Broj trajno neuspješnih poslova porastao je na "
    ],
    "Alerts off": [
      "Obaveštenja su isključena",
      "Obavijesti su isključene"
    ],
    "Alerts on while this tab is hidden": [
      "Obaveštenja su uključena kada je kartica skrivena",
      "Obavijesti su uključene kada je kartica skrivena"
    ],
    "Notifications unavailable or blocked": [
      "Obaveštenja su nedostupna ili blokirana",
      "Obavijesti su nedostupne ili blokirane"
    ],
    "Replace the passkey for this managed account?": [
      "Zameniti pristupni ključ ovog naloga?",
      "Zamijeniti pristupni ključ ovog računa?"
    ],
    "Passkey operation failed or cancelled.": [
      "Postupak sa pristupnim ključem nije uspeo ili je otkazan.",
      "Postupak s pristupnim ključem nije uspio ili je otkazan."
    ],
    "Sign in · Kiqside": [
      "Prijava · Kiqside"
    ],
    "Sign in to your dashboard": [
      "Prijava na kontrolnu tablu",
      "Prijava na nadzornu ploču"
    ],
    "Sign-in failed. Check your credentials.": [
      "Prijava nije uspela. Proverite podatke.",
      "Prijava nije uspjela. Provjerite podatke."
    ],
    "Sign in": [
      "Prijavi se"
    ],
    "Username": [
      "Korisničko ime"
    ],
    "Password": [
      "Lozinka"
    ],
    "Verification or recovery code (if enabled)": [
      "Kôd za proveru ili oporavak (ako je uključen)",
      "Kôd za provjeru ili oporavak (ako je uključen)"
    ],
    "Sign in with a passkey": [
      "Prijavi se pristupnim ključem"
    ],
    "Register passkey with credentials above": [
      "Registruj pristupni ključ pomoću unetih podataka",
      "Registriraj pristupni ključ pomoću unesenih podataka"
    ],
    "Single sign-on": [
      "Jedinstvena prijava"
    ],
    "Language": [
      "Jezik"
    ]
  };
  function label(key) {
    const lang = document.querySelector('#ks')?.lang || document.documentElement.lang;
    const pair = labels[key];
    if (!pair || !['sr', 'hr'].includes(lang)) return key;
    return lang === 'hr' ? pair[1] || pair[0] : pair[0];
  }

  const picker = document.querySelector('#login-language');
  if (picker) {
    const entries = [...document.querySelectorAll('title, main h1, main label span, main button, main a, main [role=alert]')]
      .map(element => [element, element.textContent]);
    function apply() {
      document.documentElement.lang = picker.value;
      for (const [element, original] of entries) {
        if (original) element.textContent = label(original);
      }
    }
    try {
      const saved = localStorage.getItem('kiqside.locale');
      if (['en', 'sr', 'hr'].includes(saved)) picker.value = saved;
    } catch {}
    apply();
    picker.addEventListener('change', () => {
      apply();
      try { localStorage.setItem('kiqside.locale', picker.value); } catch {}
    });
  }
  return label;
})();

## Výkonnostní benchmark & Telemetrie (`iOS`)

Měření bylo provedeno přímo na reálném zařízení (**iOS 27.0**, kondice baterie **82 %**, bez zapnutého Režimu nízké spotřeby) pomocí vestavěného diagnostického modulu při dlouhodobém přehrávání `1080p` (`H.264` / `HEVC`) i `4K` (`H.264`) obsahu.

### Přehled klíčových metrik

| Metrika | Naměřená hodnota | Stav | Poznámka z telemetrie |
| :--- | :--- | :--- | :--- |
| **Start videa (`TTFF` – 4K Wi-Fi)** | **`734 – 985 ms`** | Optimální | Okamžité hardwarové dekódování (`VideoToolbox`) |
| **Start videa (`TTFF` – 1080p Wi-Fi)** | **`1 164 – 1 250 ms`** | Optimální | Stabilní náběh obrazu včetně přednačtení bufferu |
| **Odezva přeskakování (`Seek`)** | **`11 – 92 ms`** | Bleskové | Průměrná odezva skoku v časové ose **`~41 ms`** |
| **Teplotní stav zařízení** | **`nominal`** | Bez zahřívání | Nulový tepelný throttling i po 30+ min. nepřetržitého videa |
| **Spotřeba baterie (Wi-Fi, 1080p)** | **`~20,5 % / hod`** | Úsporné | Odpovídá ~5 hod. sledování (jas 24–29 %, kondice bat. 82 %) |
| **Využití paměti RAM (UI / Katalog)** | **`54 – 188 MB`** | Nízké | Okamžité uvolnění paměti po ukončení přehrávače (`54 MB`) |
| **Využití paměti RAM (Přehrávač)** | **`213 – 399 MB`** | Stabilní | Včetně dopředného i zpětného síťového bufferu |
| **Stabilita a pády (`Crash Rate`)** | **`0 %`** | 100 % stabilní | Nulový výskyt fatálních chyb v nativní i UI vrstvě |

---

### Srovnání síťové odezvy a API

| Operace | Wi-Fi | Mobilní data (`5G / LTE`) | Popis |
| :--- | :--- | :--- | :--- |
| **Načtení domovského katalogu** | `317 – 503 ms` | `837 – 1 806 ms` | Včetně automatického denního refreshe na pozadí |
| **Vyhledání zdrojů (Pre-warm)** | `147 – 471 ms` | `205 – 849 ms` | Tiché přednačtení na pozadí po otevření detailu |
| **Načtení časů znělek (`IntroDB`)** | `260 ms` | `1 257 ms` | Asynchronní dotaz bez blokování startu videa |

---

### Architektonické optimalizace ověřené v testu
* **Hardwarová akcelerace (`VideoToolbox`):** Dekódování obrazu probíhá výhradně přes dedikovaný hardwarový čip bez zatěžování hlavního procesoru (`CPU`), což udržuje teplotní profil na hodnotě `nominal`.
* **Adaptivní řízení obnovovací frekvence:** Při skrytém ovládacím rozhraní (`HUD`) jsou z renderovacího stromu odstraněny živé GPU blur efekty (`BackdropFilter`), což umožňuje plynulé škálování frekvence displeje.
* **Správa paměti (`LRU Image Cache` & `Dispose`):** Pevný limit obrazové mezipaměti (`120 MB`) a okamžité uvolnění video textur zajišťují návrat spotřeby RAM pod `65 MB` ihned po zavření přehrávače.

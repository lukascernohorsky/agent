# Režimy CLI, TUI a GUI

Nativní Agent nově přijímá explicitní `--cli` stejně jako původní syntaxe.
CLI zůstává bez závislosti na Tcl/Tk; příkazy a návratové kódy jsou stejné.

```sh
./build/agent --cli ollama http://127.0.0.1:11434/api/chat MODEL --interactive
tclsh ui/agent.tcl --tui ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --gui ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

Dispatcher `agent.tcl` podporuje i `--cli`. Po `make install-frontends`
se nachází v `PREFIX/share/agent`. Tk se načítá pouze pro GUI.
TUI potřebuje připojený ANSI terminál; pro přesměrované vstupy a výstupy
použijte běžné CLI. V širokém terminálu zobrazuje konverzaci vlevo
a kontextový náhled vpravo, v úzkém terminálu pod sebou.

- `/preview`: přepnutí náhledu; `/preview follow`: sledování draftu nebo
  zvolené části konverzace.
- `/preview draft`: rozpracovaný text; `/preview output`: připnutý poslední
  výstup, `/preview follow-output`: průběžné sledování nejnovějšího výstupu
  (omezené zobrazovací snímky).
- `/preview line N`: připnutí existujícího řádku konverzace.
- `/preview file PATH`: explicitní výběr místního souboru pouze pro čtení,
  např. `/preview file {soubor s mezerami.txt}`. `/preview refresh` obnoví
  právě připnutý snímek; `/preview info` ukáže cestu, bajty a řádky.
  Ve viditelném náhledu souboru `/preview goto LINE` přejde na řádek,
  `/preview find LITERAL` hledá doslovně v připnutém snímku (jeden prvek
  seznamu Tcl, rozlišuje velikost písmen, nejvýše 4096 bajtů UTF-8).
  `/preview find-next` přejde na další nepřekrývající se výskyt bez cyklení.
  Náhled se posune i vodorovně, neúspěšné hledání jej nemění. Obnovení
  nebo nový výběr hledání resetuje; F5 jej zachová.
- `/preview next`, `/preview prev`: svislý posun; `/preview right`,
  `/preview left`: vodorovný posun; `/preview off`: skrytí.

Náhled je pouze pro čtení, nic neodesílá, nemění text a nespouští obsah.
Po vymazání či vytlačení řádku z historie se připnutí označí za neplatné.
Omezení zobrazení neovlivní skutečný obsah ani jeho export. Náhled souboru
přijímá pouze explicitně zvolený běžný textový soubor UTF-8 bez NUL,
maximálně 1 MiB a 20 000 logických řádků. Připnutý snímek se nemění bez
výslovné obnovy; při chybě zůstává předchozí snímek. Sledování výstupu
nereaguje na samotné příkazy náhledu. Stav `Tokens n/a` znamená, že pro
nezávislé jednorázové požadavky tohoto frontendu zatím není k dispozici
samostatný kanál naměřených tokenů, nikoli nulovou spotřebu.

Běžné řádkové zadávání je nadále výchozí. V připojeném POSIX terminálu
s UTF-8 lze volitelně zapnout okamžité klávesy:

```sh
tclsh ui/agent.tcl --tui --keys ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

F5 přepíná náhled a zachovává zvolený řádek, F6 nezávisle přepíná
kompaktní rozložení. V terminálu se standardními sekvencemi xterm
Page Up/Down posune viditelný náhled o pět řádků a Shift+šipka vlevo/vpravo
o dvacet znaků. Rozpracovaný vstup nemění ani neodesílá; skrytý náhled
zachovává pozici. Bez této podpory lze použít `/preview` a
`/compact ?on|off?`. Editor podporuje běžný pohyb a mazání znaků UTF-8,
Home/End, Ctrl-A/E/U/K/W a Enter/Ctrl-D. Viditelná svislá čára je pouze
logický kurzor. Nativní pomocný proces obnovuje nastavení terminálu při
ukončení, uzavření rodičovské roury i obsloužených signálech. Rodič navíc
uchovává stav pomocí standardního `stty -g`, takže obnoví terminál i při
samostatném neodchytitelném ukončení pomocníka. Chybí-li `stty`, použije se
běžný řádkový režim. Pozastavení ukončí režim okamžitých kláves. Nevyžaduje
další balík ani Tk; Windows, jiná kódování a starší Agent se vrátí
k původnímu řádkovému režimu. Další vývojářský editor a nativní kvalifikace
okamžitých kláves mimo Linux zůstávají otevřené.

Lokálně ověřeno na Linuxu: striktní C17 build s přesnými zdrojovými
soubory libai, oba režimy token usage, nativní CLI a dispatcher,
8/8 Tcl testů TUI, 168/168 stávajících textových testů v UTF-8 i cp1252,
instalované frontend soubory a skutečný TUI běh v pseudoterminálu
120 i 60 sloupců s izolovanou lokální odpovědí. Kompletní nativní
multiplatformní CI této změny zatím neběželo.

Tato etapa byla lokálně ověřena na Linuxu skutečnými F5/F6 bez Enter,
rozpracovaným příkazem, editací UTF-8 včetně emoji, návratem na řádkový
režim, EOF, chybou Tcl a obnovou identického nastavení termios při
ukončení, zavření roury a signálech. Samotné okamžité klávesy zatím
nejsou nativně kvalifikované na ostatních platformách.

Běžný `make check` zahrnuje přenositelné Tcl testy kláves a rozložení.
Volitelný `make check-tui-pty` na Linuxu spustí skutečný nativní test
pseudoterminálu a obnovy režimu; Python 3 je potřeba pouze pro tento
explicitní testovací cíl, nikoli pro aplikaci.


## Boční náhled GUI

F5 nezávisle zobrazí/skryje pravý panel pouze pro čtení; F8 nadále
zmenšuje panely nástrojů přepisu. F6 přepíná samostatné kompaktní
rozložení pro čtení: ukazatel Latest přesune vedle stavu, volby Wrap
a Follow ponechá v nabídce Transcript actions a dočasně skryje hledání.
Ctrl+F (na macOS také Command+F), Find transcript nebo výslovný příkaz
hledání jej znovu zobrazí. Escape ve vyhledávacím poli či Hide search
vrátí kompaktní zobrazení. Dotaz, značky, koncept, pozice čtení a připnutý
náhled se při změně rozložení zachovají; volby F5/F8 se nemění. V nabídce Transcript actions lze
připnout výběr přepisu, v Draft pak aktuální nebo odložený koncept.
Připnutý snímek zachovává přesný text (do 1 MiB); Previous/Next
prochází menší nativní stránky a F5 zachová i pozici. Clear odstraní
snímek; vymazání přepisu odstraní také připnutý výběr přepisu.
Prázdný či příliš velký nový výběr zachová předchozí snímek. Panel
přebírá písmo a paletu přepisu, nemění výběr ani koncept a nic
neodesílá. Tlačítko Open file... otevře nativní dialog pro výběr
místního textového souboru. Stejná pravidla jako v TUI vyžadují běžný
soubor UTF-8 bez NUL, do 1 MiB a 20 000 logických řádků. Panel zobrazí
název, původní bajty a doslovný text po stránkách. Refresh jej výslovně
znovu načte a vrátí na první stránku; zrušený dialog nebo chybná obnova
zachovají původní snímek. Soubor se automaticky nečte ani nepřidává
do konceptu. V nabídce Transcript actions nyní Pin latest completed
response připne poslední úspěšně dokončený výstup bez umělé hlavičky
přepisu. Follow completed responses výslovně zapne sledování dalších
úspěšných odpovědí; neúspěšný nebo částečný výstup předchozí snímek
nemění. F5 zachová viditelnost panelu, nová úspěšná odpověď začne
na první stránce, připnutá odpověď si pozici zachová. Prázdná úspěšná
odpověď se odliší od čekání. Clear transcript smaže poslední odpověď
i její náhled/sledování. Náhled sám nic neodesílá, nevolá poskytovatele
a automaticky nečte soubory.


## Volitelná nativní konverzace v GUI a TUI

Spuštění bez přepínače zůstává jednorázové. Nový režim uchovává úplné
nativní dvojice uživatelských a odpovědních zpráv mezi výslovnými dotazy:

```sh
tclsh ui/agent.tcl --gui --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --tui --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/agent.tcl --tui --keys --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
tclsh ui/terminal.tcl --session ./build/agent ollama http://127.0.0.1:11434/api/chat MODEL
```

Nabídka Session nabízí New session, Save session, Resume session a
Choose model. V terminálu/TUI slouží `/session-new`, `/session-info`,
`/session-save PATH`, `/session-resume PATH` a `/session-model MODEL`.
Hodnota je jediný doslovný prvek seznamu Tcl, např.
`/session-save {moje konverzace.agsess}`; nikdy se nevyhodnocuje.
Model se mění pouze v prázdné konverzaci. Stav zobrazuje počet úplných
dvojic, bajty a skutečně naměřené tokeny poslední odpovědi (jinak n/a).
Příkazy nativního interaktivního CLI zůstávají beze změny.

Pouze výslovné Send (nebo běžný zadaný dotaz či odeslání konceptu)
odešle konverzační historii poskytovateli. Nativní transakce vrátí
odpověď a úplný nový archiv jako jeden omezený verzovaný binární rámec;
při chybě nebo neúplném uložení zůstane předchozí konverzace zachována.
Discard pending result zahodí místní čekající výsledek, nikoli
prokazatelně zruší již odeslaný vzdálený požadavek. Žádné automatické
opakování, vybírání modelu, čtení souborů ani spouštění nástrojů.
Limit je 128 plných dvojic a celkově 1 MiB textu historie; při zaplnění
uživatel výslovně založí novou relaci. Vymazání přepisu mění pouze
zobrazení; kontext resetuje New session.

Uložení vytváří výhradně nový místní nešifrovaný archiv soukromé
konverzace. Obnovení v prázdné relaci plně ověří formát, poskytovatele
a model bez vzdáleného požadavku. Zobrazí počet obnovených dvojic a obnoví jejich řádky v původním pořadí
rolí. Běžný UTF-8 text zůstane doslovný; neplatné UTF-8, NUL, CR a další
řídicí bajty se bezpečně zobrazí vratně jako `\xNN`. Výjimečně dlouhá
zpráva (nad 16 KiB, řádek nad 2048 znaků, více než 256 zobrazovaných řádků
nebo escapovaná zpráva nad 512 původních bajtů) dostane jasné označení
dvojice a velikosti. Obvyklý limit přepisu platí, celý přesný archiv se
nemění a při dalším výslovném Send je součástí kontextu.

Nabídka Session nabízí **View session history...** pro neměnný náhled
aktuální historie a **Preview archive...** pro výběr archivu se stejným
poskytovatelem a modelem bez jeho obnovení. Zobrazí identitu, číslo
dvojice, roli a původní bajty; User/Assistant a Previous/Next vybírají
zprávu, jednotlivé úplné stránky jsou v panelu F5. V terminálu/TUI slouží
`/session-history`, `/session-turn N user|assistant [PAGE]`,
`/session-preview PATH` a `/session-current`. TUI zobrazí zvolenou
stránku v náhledu s obvyklým posunem a F5. Náhled nemění aktivní
konverzaci, koncept ani výběr přepisu a nic neodesílá. Výslovné Resume
nahradí předchozí zobrazení, zachová koncept, ale záměrně nepřenáší
výběr ze starého přepisu na jiné řádky. Formát je kompatibilní s archivy nativního
CLI, měření tokenů se do něj neukládá. Relace je v paměti, pro nativní
požadavek používá místní dočasný archiv; automatické trvalé ukládání
ani obnovení při startu není zapnuté. CLI/headless nemá novou závislost
na Tk. GUI katalog modelů, ověřené vzdálené zrušení a nástroje s výslovným
schvalováním patří do dalších
oddělených etap.


## Explicitní pracovní adresář (nativní CLI, POSIX)

```sh
agent --workspace list /absolutni/vybrany/adresar
agent --workspace list /absolutni/vybrany/adresar podadresar
agent --workspace preview /absolutni/vybrany/adresar 'soubor s mezerami.txt'
```

Jde o výslovně zvolený místní adresář. Každá komponenta cesty je otevřena
relativně k deskriptoru otevřeného adresáře bez následování symbolických
odkazů (i v samotném kořeni). Použij skutečnou absolutní cestu, nikoli odkaz.
Relativní cesta nesmí obsahovat prázdnou komponentu, `.` ani `..`; limit
je 4096 bajtů a 64 komponent na průchod. Výpis nejvýše 256 položek nevstupuje
do podadresářů automaticky; stav 3 označuje omezený výpis, stav 2 odmítnutí.
Názvy jsou bezpečně escapovány mimo tisknutelné ASCII včetně zpětného
lomítka, nejedná se o příkazy shellu. Náhled čte pouze běžný soubor
do 1 MiB a 20 000 řádků platného UTF-8 bez NUL; řídicí znaky a zpětné
lomítko zobrazí jako escape sekvence. Neplatný soubor neposkytne částečný
náhled. Nejde o izolaci OS ani atomický snímek při souběžném přejmenování;
pevné odkazy a připojené souborové systémy mají běžnou sémantiku OS.

Příkazy nic nespouštějí z obsahu souborů, nemění soubory, nekontaktují
poskytovatele a nemění konverzaci ani rozpracovaný text. Windows tuto
novou funkci zatím výslovně odmítá, dokud nebude bezpečně řešeno nativní
chování reparse points. Původní přímý náhled GUI/TUI zůstává beze změny.
Nová nabídka GUI **Read-only workspace...** otevře pole kořene a relativní
cesty; výběr adresáře pouze vyplní pole. Tlačítka List/Preview připnou
nativní výsledek v bočním náhledu bez změny konverzace, výběru a konceptu.
V TUI slouží `/workspace root PATH` (výběr a výpis), `/workspace list ?REL_DIR?`,
 `/workspace preview REL_FILE`, `/workspace clear`, dále
`/workspace find LITERAL`, `/workspace find-next` a `/workspace goto ROW`.
V dialogu GUI mají odpovídající tlačítka Find/Find next a Go. Hledá se
doslovně v připnutém escapovaném zobrazení, rozlišuje se velikost písmen,
nejvýše 4096 bajtů UTF-8 na jednom řádku, bez opětovného čtení disku.
Další výskyt nepřetáčí hledání na začátek; neplatná nebo nenalezená shoda
ponechá zobrazení. Nový úspěšný výpis/náhled hledání resetuje.
GUI zobrazí začátek shody na příslušné stránce náhledu. Cesty jsou doslovné prvky
seznamu Tcl, např. `/workspace root {/home/ja/muj projekt}`. F5 i dosavadní
posun náhledu fungují dál. Žádné automatické procházení či obnovení.
Escapovaný zobrazovaný výsledek má samostatný limit 1 MiB; odmítnutí
ponechá předchozí náhled. Obě UI používají pevný nativní protokol s kódovanými
doslovnými cestami bez náhradního čtení v Tcl. Windows oznámí nedostupnost
pracovní oblasti, nikoli původního přímého náhledu souboru. Kořen je cesta
znovu otevřená při každé výslovné akci, nikoli trvalý deskriptor nebo atomický
snímek adresáře.

Podrobnosti: [plán nativní kvalifikace Windows](../workspace-windows-qualification.md).

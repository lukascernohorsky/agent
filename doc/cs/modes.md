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
do konceptu. Automatické sledování výstupu a souborů zatím není součástí
této etapy GUI.

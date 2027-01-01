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
- `/preview draft`: rozpracovaný text; `/preview output`: poslední výstup
  (omezený zobrazovací snímek).
- `/preview line N`: připnutí existujícího řádku konverzace.
- `/preview next`, `/preview prev`: posun; `/preview off`: skrytí.

Náhled je pouze pro čtení, nic neodesílá, nemění text a nespouští obsah.
Po vymazání či vytlačení řádku z historie se připnutí označí za neplatné.
Omezení zobrazení neovlivní skutečný obsah ani jeho export.

První etapa používá běžné řádkové zadávání příkazů. Okamžité klávesy
F5/F6, další rozložení pro vývojáře a plnohodnotný celoobrazovkový editor
jsou navazující vývoj; nativní TUI kvalifikace Windows/macOS/BSD ještě
není potvrzená.

Lokálně ověřeno na Linuxu: striktní C17 build s přesnými zdrojovými
soubory libai, oba režimy token usage, nativní CLI a dispatcher,
8/8 Tcl testů TUI, 168/168 stávajících textových testů v UTF-8 i cp1252,
instalované frontend soubory a skutečný TUI běh v pseudoterminálu
120 i 60 sloupců s izolovanou lokální odpovědí. Kompletní nativní
multiplatformní CI této změny zatím neběželo.

# Sdílený systémový vzhled (UI-N07)

IDE a Agent používají bitově totožný čistě Tcl modul
`nativeui/appearance.tcl` pro plán sond, poslední platný snímek
nastavení a životní cyklus časovačů. Každá aplikace jej distribuuje
samostatně a GUI adaptéry si samy řídí ovládací prvky; nativní CLI,
TUI a libai nemají novou závislost na Tk.

Agent v režimu System nyní při spolehlivě zjištěném motivu na
podporovaných X11 desktopech (XFCE, GTK, KDE) aktualizuje barvy přepisu
a náhledu návrhu. Bez platného důkazu o motivu se ponechají systémové
barvy Tk. Změna písma nemění uživatelský zoom; ruční Light/Dark/Contrast
ruší sledování, znovuzvolení System jej obnoví. Zrušení kořenového
okna ruší časovač. Nejde zatím o nativní systémové oznámení macOS/Windows
ani úplnou adaptaci DPI, ikon, motivu/velikosti kurzoru či všech widgetů.

Skutečný Tcl8.6 event-loop model (9/9), kurzor (10/10), text (168/168)
a instalované frontend soubory prošly; připravené reálné Tk kontroly
přepisu, výběru, zoomu a náhledu musí potvrdit nativní CI.

**English:** The shared module is pure Tcl; the Agent adapter updates
only its System reading surfaces when supported desktop color evidence
is available, retains native fallbacks and manual palettes, and never
changes transcript text or zoom.

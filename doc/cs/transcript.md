# Práce s přepisem v grafickém rozhraní Agent

[English README](../../README.md)

Přepis zobrazuje pouze místně uchovávaný text, nikoli kontext modelu.
Stabilní koordinované sestavení z 30. 12. 2026 je zachyceno v části
[Ověření stabilní verze](#ověření-stabilní-verze-30122026). Pro reprodukci
použijte větev `stable/ci-2026-12-30` Agenta i libai.
Vyhledávání a ovládací prvky přepisu neodesílají připravený dotaz.

- **Transcript tools** nebo klávesa F8 zobrazí/skryjí panely navigace,
  exportu a velikosti písma. Skrývání vrací prostor textu zejména na
  malém displeji. Vstup dotazu, odeslání, vyhledávání, zalamování,
  informace o vyřazených řádcích a sledování nového výstupu zůstávají
  k dispozici. Nabídka **Transcript actions** zachovává navigaci, výběr,
  kopírování, místní uložení a informace i ve skrytém režimu. Stavová
  informace zůstává viditelná. Výběr, dotaz, značky vyhledávání a nastavení se nemažou.
- S fokusem v přepisu Ctrl+Plus nebo Ctrl+Equals zvětší text,
  Ctrl+Minus jej zmenší a Ctrl+0 vrátí výchozí velikost
  (na macOS lze použít Command). Klávesy fungují i při skrytém panelu.
- **Follow new output** sleduje nejnovější výstup. Ruční svislé posouvání
  nebo nalezená shoda sledování pozastaví. Trvale viditelné tlačítko
  **Latest** počítá neprázdné přírůstky přepisu během pozastavení (nikoli
  požadavky, tokeny ani nepřečtené řádky); zahrnuje i místní stavové zprávy.
  Uchovávání textu je nezávislé. **Latest** nebo opětovné
  zapnutí sledování vrátí nejnovější výstup. Skrytí a zobrazení panelů
  nemění nastavení sledování. Pozice v pozastaveném přepisu se zachová,
  pokud to rozsah viditelného textu dovolí.
- Ctrl+F zaměří hledání, F3/Shift+F3 hledají další/předchozí doslovnou
  shodu; **Match case** rozlišuje velikost písmen. **Highlight matches**
  označí nejvýše prvních 500 nepřekrývajících se shod. **Clear marks**
  odebere tyto značky. Změna textu, dotazu nebo volby velikosti písmen
  označení zneplatní.
- Ctrl+A/C v přepisu vybere/zkopíruje text; Escape zruší výběr.
  **Save transcript...** a **Save selection...** ukládají viditelný
  přepis/výběr jako UTF-8. Ovládací prvky nemění neodeslaný dotaz.

Klávesové zkratky ve vstupních polích se nemění, s výjimkou F8
pro přepnutí viditelnosti panelů.


### Rozpracovaná zpráva

Nabídka **Draft** umožňuje bezpečně odložit jediný rozepsaný vstup v paměti
okna, obnovit jej do prázdného vstupu nebo vyměnit dva rozepsané vstupy.
Zachovává pozici kurzoru a výběr. Odložený vstup se nikdy automaticky
neodesílá, neukládá na disk ani nepřepisuje rozpracovaný text. Discard zahodí
jen odloženou zprávu. Limit je 1 MiB v UTF-8; zavřením okna koncept zaniká.

Při selhání již spuštěného grafického požadavku se původní zpráva, kurzor
a výběr uchovají v samostatném paměťovém slotu (nejvýše 1 MiB UTF-8).
V nabídce Draft lze použít **Restore last failed prompt** do prázdného
vstupu, **Park last failed prompt** do volného odloženého slotu nebo
**Discard last failed prompt**. Obsazený aktuální ani odložený koncept
se nepřepíše. Teprve další neúspěšný spuštěný požadavek nahradí starší
neúspěšnou zprávu; úspěch, lokální příkazy ani vymazání přepisu ji neruší.
Pokud se proces vůbec nepodaří spustit, aktuální vstup zůstane nedotčen.
Obnovení nic neposílá a nic neukládá na disk; Send zůstává samostatnou
volbou. Zavřením okna neúspěšná zpráva zaniká.

### Záložky v grafickém přepisu

V nabídce **Transcript actions** uloží **Bookmark reading position** horní
viditelný logický řádek (nikoli zalomený řádek zobrazení). **Go to bookmark**
nabídne až 32 zachovaných pozic podle aktuálních čísel řádků; přechod na
záložku pozastaví automatické sledování nového výstupu. Záložku lze odebrat
na nynější pozici nebo vymazat všechny. Vyřazení starších řádků pozice
přečísluje, vyřazené záložky nezamění za jiný obsah. Vymazání přepisu
vymaže jeho záložky. Nabídka je dostupná i se skrytými panely F8.
Jde výhradně o paměť této relace: žádné ukládání na disk, změny přepisu,
konceptu ani síťové požadavky. Grafické ověření záložek prošlo v nativním CI #118 (71/71 v obou úlohách).


### Lokální přepis v terminálu

Tcl terminál nabízí `/transcript` (zobrazení), `/transcript-info`
(statistiky), `/transcript-clear` (vymazání lokálního přepisu),
`/transcript-find LITERAL` (max. 100 odpovídajících řádků),
`/transcript-find-context LITERAL` (navíc jeden sousední řádek na každé
straně, sloučené skupiny, shody označené `*`, nejvýše 300 řádků) a
`/transcript-save PATH` (výslovný export do nového souboru UTF-8/LF).
V paměti zůstávají jen úspěšné zobrazené výměny s odstraněnými řídicími
znaky, nejvýše 2000 logických řádků a 4 MiB UTF-8. Přepis se nikdy
automaticky nezapisuje ani neposílá modelu; stávající soubor se
nepřepisuje a lokální příkazy nemění statistiky požadavků.

Delší text lze číst po stránkách nejvýše 40 logických řádků:
`/transcript-page` ukáže aktuální stránku (napoprvé od nejstaršího
uchovaného řádku), `/transcript-page ČÍSLO` začne od uvedeného řádku,
`/transcript-prev` a `/transcript-next` přejdou na předchozí či další
stránku a `/transcript-tail` ukáže posledních 40 řádků. Číslování
odpovídá výsledkům `/transcript-find` v aktuálně uchovaném přepisu,
nikoli číslům požadavků či tokenů. Přidání odpovědi nepřesune
začátek čtené stránky; pokud uchovávání její první řádek vyřadí,
terminál na to upozorní a zobrazí stránku od nejstaršího dostupného
řádku. Vymazání přepisu resetuje pozici. Příkazy zůstávají místní:
neodesílají požadavky, nemění výstupní stav ani statistiky a nic
nezapisují na disk. Nesprávné argumenty nespouštějí požadavek.

### Záložky v terminálu

`/transcript-bookmark ČÍSLO` uloží zadaný uchovaný řádek; bez čísla
uloží první řádek aktuální stránky (před prvním stránkováním nejstarší
dostupný řádek). `/transcript-bookmarks` vypíše nejvýše 32 záložek
se stabilními desetinnými identifikátory a aktuálními čísly řádků.
`/transcript-bookmark-go ID` přejde na stránku od této pozice,
`/transcript-unbookmark ID` záložku odebere a
`/transcript-bookmarks-clear` odstraní všechny bez změny pozice.
Vyřazení starších řádků pouze přečísluje zachované záložky; vyřazené
pozice se odstraní. Vymazání přepisu smaže záložky a jejich dřívější
identifikátory se v téže relaci znovu nepoužijí. Žádný z těchto příkazů
neodesílá požadavek, nemění statistiky ani nezapisuje na disk.

### Přechod na uchovaný řádek grafického přepisu

Přesný rozsah uchovaných řádků zobrazí terminálový příkaz
`/transcript-show-lines PRVNÍ POSLEDNÍ`; příkaz
`/transcript-save-lines PRVNÍ POSLEDNÍ CESTA` vytvoří pouze nový soubor
UTF-8/LF včetně prázdných řádků a původního koncového odřádkování.
Neplatný či obrácený rozsah zůstává místní operací. V GUI je v nabídce
**Transcript actions → Select retained lines...** výběr celých řádků
včetně obou mezí pro následné výslovné kopírování nebo uložení.
Zachovaný rozsah lze po odstranění starších řádků přepočítat.
Odstraněný, vymazaný nebo změněný rozsah je odmítnut do obnovení seznamu.
Žádný z příkazů text neodesílá, nemění rozepsaný návrh ani počítadla požadavků.

**Transcript actions → Go to retained line...** zachytí číslování
uchovaných řádků při otevření okna. Přidání odpovědi a vyřazení starších
řádků nepřesměruje zvolený řádek na jiný obsah. Vyřazený řádek nebo
vymazání přepisu přechod odmítne; **Refresh** zachytí aktuální číslování.
**Reading position** ukáže aktuální logický řádek a celkový počet.
Příkazy pouze procházejí lokální zobrazení, nepřepisují vstup, záložky,
výběr ani statistiky a nespouštějí požadavek.

Editor dotazu průběžně zobrazuje skutečný počet bajtů UTF-8 a zbývající
místo (nebo překročení) stávajícího limitu 1 MiB. Odložený koncept má
samostatný počet bajtů, nezmenšuje limit aktuálního dotazu. Nejde o odhad
tokenů. Text zůstává upravitelný a stávající kontroly odeslání a odložení
se nemění.

Nabídka Draft nabízí zalomený náhled aktuálního nebo odloženého konceptu
pouze pro čtení. Náhled nic neodesílá, neukládá ani neprohazuje. Změna
zobrazeného konceptu náhled zavře; změna druhého jej ponechá. Platí
dosavadní limit 1 MiB UTF-8.


### Přehled konverzace

Nabídka **Transcript actions → Conversation outline...** zobrazuje
nejvýše 100 nejnovějších uchovaných úseků dotazů a odpovědí v
chronologickém pořadí. Filtr All/Prompt/Response, Refresh a Go (nebo
dvojklik) umožní přejít na uchovaný řádek. Úseky vznikají ze skutečných
událostí zobrazení, ne z textu připomínajícího značku role; místní
nápověda ani stav nejsou úseky. Po odstranění starších řádků se přepočítá
číslování; částečně zachovaný úsek vede na první dostupný řádek,
zaniklý úsek nebo snímek před vymazáním přepisu je odmítnut. Přehled
nekopíruje text přepisu a jeho používání neodesílá požadavek ani
nemění koncept, výběr, statistiky nebo uložená data.

### Barvy pro čtení v grafickém přepisu

V nabídce **Transcript actions → Reading colors** lze vybrat systémové
barvy (System), světlé (Light), tmavé (Dark) nebo vysoký kontrast (High
contrast). Volba ovlivňuje přepis a otevřený náhled konceptu pouze pro
čtení. Nový náhled převezme vybranou paletu. System obnoví skutečné
původní barvy každého widgetu včetně výběru a zvýraznění hledání.
Paleta nemění text, výběr, hledání, písmo, zalamování ani sledování
přepisu. Platí jen pro aktuální relaci, nemění globální motiv a nic
neukládá. Nabídka je dostupná i při skrytých pomocných panelech.

### Rozšířený lokální editor dotazu

Draft → Edit in expanded composer otevře samostatný víceřádkový
nativní Tk editor se zalamováním, Undo a živou kontrolou bajtů UTF-8.
Dočasný obsah se neodesílá ani neukládá. Apply mění pouze aktuální
dotaz, pokud se od otevření nezměnil, vyhovuje stávajícímu limitu
1 MiB a nativní vstup zachová přesný obsah. Nezměněný Apply ponechává
kurzor a výběr. Při změně aktuálního konceptu nebo překročení limitu
přepis odmítne; je možné změny výslovně zahodit a editor znovu otevřít.
Oba režimy zobrazují, zda obsahují nepoužité úpravy. Escape, zavření okna
ani ukončení aplikace upravený text tiše nezahodí: použijte Apply nebo
výslovné Discard edits. Nezměněný editor se zavře běžně.
Běžné odeslání je stále samostatná akce.

Rozšířený editor má lokální doslovné hledání bez rozlišení velikosti
písmen. Ctrl+F (na macOS Command+F), Enter/Shift+Enter, F3/Shift+F3
nebo tlačítka Previous/Next přecházejí mezi nálezy cyklicky. Zvýrazní se
jen aktuální nález, bez změny kurzoru či textu. Změna dotazu nebo textu
zvýraznění zruší. Platí limit 4 KiB pro dotaz a 1 MiB pro koncept
v UTF-8. Hledání neodesílá žádná data.

V rozšířeném editoru lze použít Go to line (Ctrl+G, na macOS Command+G)
pro přechod na začátek logického řádku nezávisle na zalamování. Ukazatel
pozice sleduje skutečný kurzor a počet řádků. Přijímá desetinná čísla
včetně úvodních nul; neplatná čísla či čísla mimo rozsah odmítne bez
změny kurzoru a výběru. Koncový nový řádek tvoří skutečný prázdný
řádek, interní koncový znak Tk se nepočítá. Navigace nic neodesílá.

Položky **Range first**, **Last** a **Before** slouží s tlačítky
**Delete rows**, **Move rows** a **Copy rows** k úpravě uzavřeného rozsahu existujících
řádků. Přesun a kopírování používají původní číslování; Before o jedna větší než
poslední existující řádek znamená konec konceptu. Počet Rows nezahrnuje
pomyslný řádek za posledním LF (Go to line na tuto prázdnou pozici
kurzoru přejít může). Zadávej kladná desetinná čísla bez úvodních nul.
Přesun dovnitř rozsahu nebo bezprostředně za něj nic nezmění.
Každá platná úprava je jeden nativní krok Undo/Redo, při přesunu
se zachová UTF-8 BOM, LF/CRLF i koncový nový řádek. Nejednoznačné
hranice, odstranění celého obsahu a neplatné rozsahy se odmítnou.
Kopírování vloží původní rozsah před zvolený řádek, i dovnitř rozsahu.
Zdroj zůstává, zachovává se BOM, LF/CRLF i koncový LF a platí limit
bajtů konceptu. Nejednoznačné hranice se odmítnou.
U aktuálního i odloženého konceptu se změny projeví až po Apply;
nic se neposílá modelu.


**Select rows** označí přesně zadané původní řádky včetně jejich
oddělovačů bez změny konceptu; výběr lze zkopírovat běžnou funkcí Copy.
**Save rows...** uloží stejný rozsah do nového souboru UTF-8. Obě akce
používají pouze First a Last; Before se ignoruje. Zachovají původní bajty,
včetně BOM, pokud rozsah začíná řádkem 1, a vybraných LF/CRLF. Pokud
poslední řádek nemá oddělovač, nedoplní se; za koncovým LF neexistuje
další řádek rozsahu. Ukládání zachytí snímek před otevřením dialogu,
existující soubor nepřepíše, neplatný rozsah či neplatný nebo nadlimitní
text odmítne. Historie úprav, aktuální ani odložený koncept se nezmění
a žádný požadavek se neodesílá.

**Replace in rows (exact)** omezuje doslovnou náhradu s rozlišením velikosti
písmen na rozsah First–Last a používá stávající pole Find a Replace.
Na rozdíl od Replace all nehledá přes původní oddělovače řádků. Zachovává
úvodní BOM, LF/CRLF i ukončení posledního řádku; dotaz ani náhrada nesmí
obsahovat CR, LF nebo NUL. Prázdná náhrada odstraní shodu, nejednoznačná
hranice řádků se odmítne. Nejvýše 1024 původních shod se nahradí v jediném
kroku undo; nově vložený text se znovu nehledá. Limity bajtů stále platí.
Before se ignoruje, koncept se změní až po Apply a nic se neodesílá.

**Order rows** přeuspořádá obsah původních řádků v rozsahu First–Last
podle výběru **ascending**, **descending** nebo **reverse**.
Vzestupné/sestupné řazení používá doslovné pořadí znaků Tcl s rozlišením
velikosti písmen, nikoli jazykové či číselné řazení; reverse jednoduše
obrátí pořadí obsahů. Hranice LF, CRLF i neukončeného konce souboru zůstanou
na původních pozicích, nepřesouvají se s textem. Případný úvodní BOM
zůstává metadaty; text mimo rozsah zůstane přesný a Before se ignoruje.
Najednou lze seřadit nejvýše 16 384 řádků v dosavadním limitu bajtů.
Nejednoznačné nové hranice (např. přesun prázdného řádku na neukončený
konec či samostatného CR před LF) se odmítnou. Úspěšná změna je jediný
krok undo, shodná či odmítnutá úprava nemění text ani historii.
Skutečný koncept se nezmění až do Apply a nic se neodesílá.

**Indent rows** a **Unindent rows** pracují s rozsahem First–Last a
volbou Spaces (1–16, výchozí 4). Odsazení přidá přesný počet mezer ASCII;
opačná operace odebere pouze celý odpovídající prefix. Tabulátory a kratší
prefixy zůstanou beze změny. Prázdné řádky, Unicode, původní BOM, LF/CRLF
a konec souboru se zachovají; nejednoznačná nová hranice je odmítnuta.
Platí limit 16 384 řádků a dosavadní limit bajtů. Změna je jeden krok
undo; shoda nebo odmítnutí zachová text i historii. Before se ignoruje.
Aktuální nebo odložený koncept se nezmění až do Apply a nic se neodesílá.

**Trim trailing spaces/tabs** odstraní pouze koncové mezery a tabulátory
ASCII ve vybraných řádcích First–Last. Úvodní a vnitřní mezery, Unicode,
BOM a původní LF/CRLF zůstanou beze změny. Novou nejednoznačnou hranici
nebo vyprázdnění neukončeného posledního řádku odmítne. Platí limit
16 384 řádků; změna je jediný krok undo. Shoda či odmítnutí zachová
historii. Koncept se nepoužije a žádný požadavek se neodesílá.

**Review changes** porovnává rozšířený koncept se snímkem při otevření
editoru. Ukáže přesné počty bajtů UTF-8 a logických řádků a přítomnost
úvodního BOM před úpravou i po ní. Rozlišuje LF, CRLF a neukončený poslední
řádek. Uvede nezměněné řádky na začátku a konci. Zobrazí souvislý rozsah
změn (nikoli rozdíly jednotlivých řádků), který může zahrnovat nezměněné řádky
mezi oddělenými úpravami. Aktuální řádky tohoto rozsahu označí k výběru
či kopírování; pokud byly jen odstraněny, není co označit. Přehled
neobsahuje text konceptu a další úprava jej smaže. Kontrola koncept
nemění, nepotvrzuje ani neodesílá.

Volba **Convert line endings** s režimem lf či crlf v rozšířeném
editoru nebo terminálový příkaz /draft-eol lf či /draft-eol crlf
explicitně sjednotí stávající LF/CRLF. BOM, Unicode, prázdné řádky
a ukončení posledního řádku zůstávají zachovány. Osamocené CR,
neplatný text či překročení limitu se odmítnou. Změna je jeden krok
undo, shoda zachová historii. Nic se neaplikuje ani neodesílá.

**Restore original** výslovně obnoví přesný snímek při otevření
rozšířeného aktuálního nebo odloženého konceptu, včetně úvodního BOM,
smíšených LF/CRLF a neukončeného konce. Je to jediný nativní krok Undo:
Undo obnoví celý dříve upravený text, Redo obnovený originál. Pokud byl
aktuální koncept při otevření prázdný, bude rozšířený editor po obnově
prázdný. Platný originál lze obnovit i po ručním zadání neplatného nebo
nadlimitního textu; neplatný či nadlimitní originál se odmítne.
Shodná obnova nevytváří krok undo ani neruší redo. Aktuální i
odložený koncept zůstává beze změny do Apply, nadále se kontroluje revize.
Nic se neodesílá.

Pole **Replace** používá stávající dotaz Find. Tlačítka Replace match a
Replace all nahradí zvýrazněný nález nebo všechny nepřekrývající se
nálezy v rozšířeném konceptu. Hledání je doslovné, bez rozlišení velikosti
písmen; prázdná náhrada nalezený text smaže. Vložená náhrada se znovu
neprohledává. Každá úspěšná změna je jedním nativním krokem Undo/Redo.
Dotaz i náhrada mají limit 4 KiB UTF-8, výsledek musí vyhovět dosavadnímu
limitu 1 MiB a více než 1024 nálezů se odmítne bez částečného přepsání.
Neplatný nebo chybějící nález nemění text ani kurzor. Aktuální i
odložený koncept zůstávají nedotčeny až do samostatného Apply;
nahrazování nic neodesílá.

**Draft → Edit parked draft in expanded composer...** otevře existující
odložený koncept pro samostatné úpravy se stejnými nástroji Find/Replace,
Undo a navigací po řádcích. Nadpis okna a tlačítko Apply označují odložený
koncept. Apply mění pouze odložený koncept, i pokud se mezitím změnil
aktuální dotaz. Pokud byl odložený koncept změněn, zrušen, prohozen nebo
znovu vytvořen, Apply odmítne přepis pomocí samostatné revize, a to i při
shodném textu. Prázdný koncept se odmítne; k odstranění slouží výslovná
volba Discard parked prompt. Před uložením se kontroluje stávající limit
bajtů a přesná reprezentace nativního vstupu, aby následný Restore
obnovil text beze změny. Nezměněný Apply ponechá původní pozici kurzoru
a výběr odloženého konceptu, Discard edits nemění žádný skutečný koncept.
Otevřeno může být pouze jedno rozšířené okno; žádost o druhý rozsah
nikdy nepřepíše rozpracovaný lokální obsah.

### Výslovný import a export konceptu

V obou rozsazích rozšířeného editoru jsou tlačítka **Insert text file...**
a **Save draft copy...**. Vložení čte pouze vybraný běžný soubor,
přijímá platné UTF-8 bez nulových znaků včetně doplňkových znaků Unicode
a zachová konce řádků i případnou UTF-8 BOM doslova. Nahradí výběr nebo
vloží text na pozici kurzoru jako jeden nativní krok Undo/Redo; interní
koncový znak Tk se nezapočítává. Prázdný, neplatný či příliš velký soubor
a výsledek překračující dosavadní limit konceptu 1 MiB se odmítne bez
změny obsahu. Změna obsahu, kurzoru či výběru nebo zavření a nové
otevření editoru během výběru souboru také vložení odmítne. Uložení
zachytí dočasný obsah před výběrem cesty, vytvoří pouze nový soubor
UTF-8 a nikdy nepřepíše existující soubor. Zrušení výběru nic nemění.
Žádná akce sama neaplikuje koncept, nenačítá ani neukládá soubory
automaticky a neodesílá požadavek; vložený obsah zůstane do samostatného
Apply dočasný.

### Volitelný formát JSON v nativním CLI

Proměnná `AGENT_RESPONSE_FORMAT=json-object` výslovně požádá Ollama nebo
llama.cpp o JSON objekt; vyžaduje příslušné API libai. Nenastavená hodnota
nebo `text` zachovává původní textový požadavek. Neplatné hodnoty se
odmítají před síťovým požadavkem. Ověřený úplný JSON objekt je vrácen
doslovně jako data; nejde o ověření schématu či schopnosti serveru.
Nic se automaticky neinterpretuje, nespouští ani neopakuje. Neplatný JSON,
neúplný objekt, duplicitní klíč nebo překročený limit parseru znamená selhání
bez částečného výstupu či zápisu do historie. Koncept zůstane při selhání
uložen v paměti. Při načtení archivu se používá aktuálně zvolený formát.
Starší libai podporuje text, ale režim JSON objektu jednoznačně odmítne.

### Volitelné ukončovací sekvence

Nativní CLI umožňuje nastavit až čtyři sekvence `AGENT_STOP_1` až
`AGENT_STOP_4`. Proměnné musí navazovat od první, každá obsahuje
1–256 bajtů platného UTF-8, nesmí být prázdná ani duplicitní.
Mezery, čárky, LF, CR a tabulátory jsou doslovné, nic se nedělí ani
neořezává. Bez nastavených proměnných se parametr vůbec neodesílá.
Starší libai explicitní nastavení odmítne. Jde o předvolbu serveru,
nikoli ověření jeho schopností; vrácený text se na klientovi nikdy
nezkracuje. Sekvence lze kombinovat s nastavením generování, samplingem
a JSON formátem. Archiv uchovává zprávy, ne nastavení modelu, při
obnovení se používají aktuální předvolby.

### Víceřádkový koncept v terminálu

Nativní režim `agent … --interactive` podporuje stejných sedm paměťových
příkazů (begin, end, abort, show, info, send, discard). Po obvyklé
normalizaci CRLF zachovává bajty vstupu, spojuje řádky LF a nebezpečné či
netisknutelné bajty zobrazuje jako `\xNN`. Limit konceptu 1 MiB je oddělený
od limitu historie; při nedostatku místa se odeslání odmítne ještě před
síťovým požadavkem. Neplatný vstup se dočte až k ukončovacímu příkazu,
neúspěšné odeslání koncept zachová, úspěšné jej vymaže. Nativní režim
nemá načítání ani ukládání konceptu do souboru a nic neukládá automaticky.

Tcl terminál podporuje lokální koncept uchovaný pouze po dobu relace.
Příkaz `/draft-begin` zahájí zadávání doslovných řádků a `/draft-end`
uloží dočasný koncept bez odeslání. Řádky se spojují LF; koncový prázdný
řádek zachová koncové LF. Pouze `/draft-end` a `/draft-abort` ukončují
zadávání. Ostatní příkazy, například `/help` či `/quit`, jsou v této
fázi doslovným obsahem. Před ukončovací příkaz přidejte další lomítko,
pokud jej chcete vložit jako text, například `//draft-end`.
Abort nebo EOF rozpracovaný vstup zahodí. Neplatný nebo nadměrný vstup
se nepovažuje za běžné dotazy: terminál jej pouze dočte do výslovného
ukončení zadávání.

`/draft-show` zobrazí bezpečně upravený lokální text, `/draft-info`
počet logických řádků a bajtů UTF-8, `/draft-discard` koncept odstraní.
Pouze `/draft-send` jej odešle jako samostatný požadavek, i kdyby celý
text odpovídal lokálnímu příkazu. Úspěšné odeslání koncept vymaže,
neúspěšné jej ponechá pro výslovný nový pokus. Běžné dotazy jsou na
konceptu nezávislé. Platí dosavadní limit 1 MiB UTF-8, nulový znak se
odmítne a odeslání se zastaví, pokud by kódování terminálu změnilo
bajty (používejte prostředí UTF-8). Lokální příkazy nemění statistiky
požadavků. Nové zadávání nebo načtení existující koncept nepřepíše.

`/draft-load PATH` načte vybraný běžný platný soubor UTF-8 bez nulových
znaků, zachová BOM a konce řádků a nic neodešle. `/draft-save PATH`
vytvoří pouze nový soubor UTF-8, odmítne existující cíl a koncept
nevymaže. Cesty s mezerami se berou doslovně za oddělovačem příkazu.
Jde o výslovné lokální souborové operace, ne automatické ukládání;
neodeslaný koncept při ukončení relace zanikne.

Příkaz `/draft-find LITERAL` zobrazí nejvýše 100 odpovídajících řádků
konceptu; řídicí znaky terminálu se při zobrazení nahradí.
`/draft-replace-all QUERY REPLACEMENT` přijímá přesně dvě doslovné položky
seznamu Tcl, například `/draft-replace-all {starý text} {nový text}`.
Prázdná náhrada `{}` odstraní výskyty. Hledání rozlišuje velikost písmen,
výskyty se nepřekrývají, text se nevyhodnocuje a nic se neodesílá.
Před nahrazením se ověřuje limit konceptu 1 MiB UTF-8, 4096 bajtů
na argument a 1024 výskytů. Odmítnutí ponechá původní text;
k úplnému vymazání slouží `/draft-discard`.
Příkaz /draft-replace-line LINE TEXT nahradí jeden existující očíslovaný
řádek, například /draft-replace-line 2 {nový text}. Obě položky seznamu
Tcl jsou doslovné; číslo řádku je kladné desítkové jako u /draft-find.
Prázdná náhrada {} ponechá prázdný řádek, zachová LF/CRLF i úvodní BOM.
Náhrada smí mít nejvýše 4096 bajtů UTF-8 bez konce řádku či nulového
znaku. Závěrečný LF nevytváří další upravitelný řádek.
Příkaz `/draft-insert-line LINE TEXT` vloží řádek před existující,
`/draft-delete-line LINE` jej odstraní včetně jeho oddělovače a
`/draft-append-line TEXT` přidá neprázdný řádek na konec. Vložení použije
oddělovač cílového řádku, u neukončeného řádku předchozí; přidání
zachová přítomnost koncového LF a použije poslední oddělovač (jinak LF).
Úvodní BOM a ostatní text zůstanou beze změny. Vymazání celého konceptu
nebo ponechání pouze BOM se odmítne; použijte `/draft-discard`. Všechny
úpravy jsou lokální a mají stejné limity.
`/draft-delete-lines FIRST LAST` odstraní rozsah existujících řádků
včetně krajních. `/draft-move-lines FIRST LAST BEFORE` přesune rozsah
před uvedený původní řádek; číslo o jedna větší než poslední existující
řádek znamená konec konceptu. Pozice uvnitř rozsahu nebo bezprostředně za
ním nic nezmění. Přesun zachová počet bajtů, BOM, počty LF/CRLF i koncový
LF. U neukončeného konce přesune hraniční oddělovač; nejednoznačný prázdný
poslední řádek či hranici se samostatným CR odmítne namísto normalizace.
Každá úspěšná úprava rozsahu má jeden krok undo. Celé vymazání je
odmítnuto jako dříve. `/draft-copy-lines FIRST LAST BEFORE` kopíruje
původní rozsah před původní řádek, i uvnitř rozsahu. Zdroj zůstává,
BOM, LF/CRLF a stav koncového LF se zachovají; nejednoznačné hranice
a překročení limitu se odmítnou. Je to jeden krok undo. Žádný z příkazů
neodesílá požadavek.
Příkaz `/draft-show-lines FIRST LAST` zobrazí vybrané existující řádky
s přesným počtem bajtů UTF-8. Terminálový výstup nahradí řídicí znaky
bezpečnými znaky a podle potřeby doplní oddělovač pouze pro zobrazení.
`/draft-save-lines FIRST LAST PATH` uloží přesné původní bajty (BOM jen
při zahrnutí řádku 1, LF/CRLF i neukončený poslední řádek zachovány) do
výhradně nového souboru. Argumenty jsou doslovné prvky seznamu Tcl;
cestu s mezerami uzavřete do jednoho prvku. Obě akce zachovávají koncept,
historii undo/redo i počet požadavků; neplatná nebo příliš velká data
ani řádky mimo rozsah se nezpracují.
`/draft-replace-in-lines FIRST LAST QUERY REPLACEMENT` provádí doslovnou
náhradu s rozlišením velikosti písmen uvnitř původních vybraných řádků.
Zachovává oddělovače i BOM a nejednoznačné hranice odmítá, platí stejný
limit 1024 shod a bajtů UTF-8 jako v rozšířeném editoru. Dotaz a náhrada
nesmí obsahovat CR, LF ani NUL. Prázdná náhrada smaže shody. Argumenty
jsou doslovné prvky seznamu Tcl (např. `{}` pro prázdnou náhradu), bez
vyhodnocení. Úspěšná změna je jediný krok undo a nic se neodesílá.
`/draft-order-lines FIRST LAST ascending|descending|reverse` provádí
stejné řazení obsahů, zachovává pozice oddělovačů, kontroluje nejednoznačné
hranice a limit 16 384 řádků jako rozšířený editor. Argumenty jsou doslovné
prvky seznamu Tcl bez vyhodnocení. Úspěšná změna je jeden lokální krok
undo, odmítnutí či shoda zachová historii. Nic se neodesílá.
`/draft-indent-lines FIRST LAST WIDTH` a
`/draft-unindent-lines FIRST LAST WIDTH` provádějí stejné lokální
odsazení přesným počtem mezer (WIDTH 1–16). Úspěšná změna je jediný
krok undo; odmítnutí či shoda zachová redo. Nic se neodesílá.
`/draft-trim-lines FIRST LAST` provádí stejné lokální odstranění koncových
mezer a tabulátorů s přesným zachováním hranic řádků a historie.
`/draft-tab-lines FIRST LAST spaces|tabs WIDTH` (1–16) převádí pouze
počáteční odsazení ASCII ve vybraných řádcích podle tabulátorových
zarážek. V editoru slouží **Leading tabs to spaces** a **Leading spaces
to tabs** s volbou Width. Druhý režim použije celé tabulátory a zbývající
mezery. Vnitřní tabulátory, BOM, LF/CRLF a konec souboru se nemění.
Platí limit 16 384 řádků a bajtový limit; změna je jediný lokální krok
undo. Odmítnutí či shoda zachová historii, nic se neodesílá.
`/draft-affix-lines FIRST LAST add-prefix|remove-prefix|add-suffix|remove-suffix TEXT`
přidá nebo odebere jeden přesný doslovný prefix či suffix na každém
vybraném řádku. Stejnou operaci poskytuje volba režimu, textové pole a
tlačítko **Apply affix** v rozšířeném editoru. Odebrání mění pouze řádky
s přesnou shodou na příslušném okraji; bez regulárních výrazů či vyhodnocení.
Například `/draft-affix-lines 1 3 add-prefix {> }` ocituje tři řádky.
TEXT musí být neprázdný, nejvýše 4096 bajtů UTF-8, bez CR, LF či NUL.
BOM, původní oddělovače, ostatní řádky a tvar EOF zůstávají zachovány;
nejednoznačné hranice se odmítají. Platí limit 16 384 řádků a bajtový
limit konceptu. Úspěšná změna je jediný lokální krok undo; odmítnutí
či shoda zachová historii. Nic se neodesílá.
`/draft-reshape-lines FIRST LAST join|split-lf|split-crlf DELIMITER`
spojí vybrané řádky doslovným oddělovačem, nebo rozdělí každý řádek
při každém nepřekrývajícím se doslovném výskytu. Spojení zachová přesný
oddělovač posledního vybraného řádku, mezilehlé nahradí zadaným (i
prázdným) řetězcem. Rozdělení vyžaduje neprázdný oddělovač; vložené
konce řádků mají výslovně zvolené LF/CRLF, všechny původní zůstanou.
Stejné operace poskytuje ovládací prvek **Join / split** rozšířeného
editoru. Například `/draft-reshape-lines 1 3 join {, }` spojí tři řádky
čárkou a mezerou. Oddělovač je doslovný, nejvýše 4096 bajtů UTF-8, bez
CR, LF či NUL. Zachová BOM, ostatní řádky, konečný tvar EOF a limit
16 384 vybraných či výsledných řádků a bajtový limit; nejednoznačné
hranice odmítne. Změna je jediný lokální krok undo; odmítnutí či shoda
zachová historii. Nic se neodesílá.
`/draft-filter-lines FIRST LAST keep|drop|unique|nonblank TEXT`
filtruje vybrané řádky; `/draft-filter-preview` se stejnými argumenty
oznámí počet řádků k odstranění bez úpravy. V rozšířeném editoru zvolte
režim a literál, potom **Preview filter** nebo výslovně **Apply filter**.
Keep/drop vyhledávají přesný literál s rozlišením velikosti písmen v
libovolné části řádku; unique zachová první výskyt každého přesného
obsahu v rozsahu a nonblank odstraní pouze prázdné řádky či řádky
tvořené ASCII mezerami a tabulátory. U unique/nonblank použijte `{}`
nebo prázdný vstup GUI. TEXT pro keep/drop musí být neprázdný, nejvýše
4096 bajtů UTF-8, bez CR, LF či NUL. Každý zachovaný řádek si ponechá
svůj přesný původní oddělovač; odstranění posledního neukončeného řádku
ponechá předchozí zachovaný oddělovač jako při běžném smazání řádku.
Původní BOM a řádky mimo rozsah zůstanou zachovány. Odmítnuto je
vyprázdnění konceptu, vznik nové úvodní BOM a více než 16 384 řádků.
Apply je jeden krok undo; náhled, odmítnutí či shoda zachová undo/redo
a nic se neodesílá.
`/draft-changes` poskytne stejný přehled pouze ke čtení vůči původnímu
konceptu po jeho zachycení či načtení souboru, nikoli pouze vůči předchozí
úpravě. Undo a redo se v přehledu projeví, ale výchozí snímek nezmění.
Zahození konceptu nebo úspěšné výslovné odeslání jej smaže; nový koncept
má nový snímek. Samotná kontrola text nezmění, nezobrazí ani neodešle.
`/draft-restore` výslovně obnoví přesný původní koncept po zachycení či
načtení souboru bez ohledu na počet dalších úprav. Změna je jediným
lokálním krokem undo, shodná obnova zachovává historii. Neúspěšné odeslání
snímek zachová; zahození konceptu nebo úspěšné výslovné odeslání jej smaže.
Příkaz nikdy nic neodesílá.
`/draft-undo` obnoví přesný text před poslední úspěšnou úpravou,
`/draft-redo` změnu znovu provede. Opakováním příkazů lze procházet
dostupné změny. V každém směru se uchovává nejvýše 32 přesných snímků
a 4 MiB textu UTF-8; při překročení hranice se zahazují celé nejstarší
snímky. Nezávisle uchovaný původní text je stále dostupný příkazem
`/draft-restore`. Nová úspěšná úprava zruší možnost opakování.
Odmítnutá či shodná změna a neúspěšné odeslání historii zachovají.
Zahození konceptu, nový koncept nebo úspěšné odeslání historii smaže.
Historie existuje pouze v aktuálním sezení a nic neodesílá. Neznámé
příkazy `/draft-*` se odmítnou lokálně a nic neodesílají.

### Výslovné ověření běhového okna Ollama (nativní CLI)

Pro nativní příkazový režim `--interactive` lze nastavit úplnou adresu
Ollama runtime odděleně od adresy chatu:

    AGENT_OLLAMA_PS_URL=http://127.0.0.1:11434/api/ps ./build/agent ollama http://127.0.0.1:11434/api/chat mistral3:latest --interactive

Pouze výslovný příkaz `/context-refresh` provede synchronní GET
s omezením 10 sekund pro přesně zadaný model. Adresa se neodvozuje z
chatu, model se nenačítá, při startu se nic neodesílá a neprobíhá
automatické dotazování ani opakování požadavků. Bez výslovné adresy,
pro llama nebo při starší libai je funkce místně nedostupná.
`/provider` oznámí konfiguraci bez zveřejnění adresy a `/context`
zobrazí poslední zjištěný stav bez dalšího požadavku.

Uvedená `context_length` načteného modelu je poslední zjištěná velikost
běhového okna, nikoli maximum modelu ani záruka kapacity dalšího
požadavku. Konfigurovaný diagnostický rozpočet i požadovaný `num_ctx`
zůstávají odděleny, i pokud odpovídají pozorované hodnotě. Pokud model
není načten nebo hodnotu nehlásí, výsledek je neznámý a předchozí
měření tokenů se zneplatní; totéž při změně kladné velikosti okna.
Opakované pozorování stejné kladné velikosti měření zachová. Při chybě
dotazu se předchozí pozorování ponechá, bez změny historie či návratového
stavu chatových požadavků. `/clear` vymaže pozorování i měření tokenů;
poskytovatel a adresy se za běhu procesu nemění; skutečná změna
modelu také zruší předchozí měření a pozorování. Tcl GUI a
terminál spouštějí nezávislé jednorázové chaty, proto tento trvalý
kontextový příkaz náleží pouze nativnímu interaktivnímu CLI.

## Ověření stabilní verze 30.12.2026

Větev `stable/ci-2026-12-30` obsahuje ověřený commit Agenta
`fa995a6c807ae5714b54b53ca9991d11765e006abce363f6b098dd0c0eaa3ccf`.
Nativní CI používá přesnou libai #115, commit
`30ac97d8347cb30a6b5892f3b1802d2c3de23b3294f50019fff27bbc4228c296`,
strom `ffd19c36afc70dc75c7bf65819cbb79a951e151cc96fd77837fd31d072dc54a4`.
Po začlenění do main prošly všechny čtyři úlohy Agenta:
[C17 #396](https://github.com/lukascernohorsky/agent/actions/runs/52845288017)
a [Native make #290](https://github.com/lukascernohorsky/agent/actions/runs/52845287975).
Ve všech třech nativních bězích (GNU make a BSD make na Linuxu, nativní
FreeBSD) prošlo 164/164 textových testů Tcl a 147/147 skutečných testů Tk,
bez přeskočených či neúspěšných případů v těchto sadách. FreeBSD zaznamenal
jádro i uživatelský prostor 15.2-RELEASE a `FREEBSD_AGENT_NATIVE_QUALIFIED`.
Samostatné libai prošlo 3/3 úloh, IDE 11/11; koordinované ověření tedy
zahrnovalo 18/18 úloh. Nejde o ověření skutečného modelu, Agenta na macOS
nebo Windows, vzdálené služby, vydaného balíčku či autonomních nástrojů.
Starší výsledky níže jsou historické kontrolní body.

Příprava dotazu z přepisu, vložení souboru, místní úpravy, náhled a
historie změn jsou oddělené od odeslání. V terminálu použijte následně
`/draft-show` a teprve výslovný `/draft-send`, v GUI samostatné Send.
Agent je samostatný; plná integrace IDE, nástrojová oprávnění a vzdálené
relace jsou nadále v plánu, nikoli automaticky aktivní.

## Nativní ověření FreeBSD

Workflow Native make doplňuje samostatný virtuální stroj FreeBSD 15.2.
Před testy se ověřuje verze běžícího jádra i uživatelského prostředí;
starší verze, STABLE a CURRENT nejsou přípustné. Ověření používá nativní
systémový make, kompletní nativní testy a instalaci přesně připnuté knihovny
libai, běžné lokální testovací přípravky i skutečné Tk testy s povinným
funkčním Xvfb. Testy modelu verze FreeBSD pod Linuxem ani samotný BSD make
pod Linuxem nejsou nativním
důkazem. Výsledek dokládá až úspěšný běh této úlohy.

Kandidát PR #102 s knihovnou libai #91 prošel na Ubuntu oběma úlohami
Native Make #150 (88/88 textových a 112/112 skutečných Tk testů v každé)
i C17 #256. Jde o výsledek tehdejší přesné revize, nikoliv o důkaz
novějšího připnutí knihovny nebo nativního FreeBSD.
Předchozí konsolidovaný kandidát #103 používal libai #92, commit
`92c43127ccdfa6c4a468e34a1fc37524a8cba4fa72bf3defdb2f131da0e073fe`,
strom `5ca6dcdb19a4aef2348945982fa52812befe7b8aa3edafa7d69df97967451cd1`.
Obě linuxové nativní úlohy i úloha FreeBSD ověřují toto připnutí.


## Výslovný katalog a volba modelu v nativním CLI

Nastavte `AGENT_MODELS_URL` na celou adresu katalogu zvoleného poskytovatele
(`/api/tags` pro Ollama nebo `/v1/models` pro llama-server).
`/models-refresh` provede jediný synchronní požadavek s limitem 10 sekund;
žádná adresa se neodvozuje z chatu, neprobíhá automatické dotazování,
načítání modelu ani opakování požadavků. `/models` zobrazí poslední úspěšný
výsledek. Při chybě zůstane starý katalog; úspěšný prázdný výsledek jej
vyprázdní. Pořadí i duplicity se zachovávají, hvězdička označuje přesnou
shodu s vybraným modelem. Nezobrazitelné a ne-ASCII bajty i zpětné lomítko
se zobrazí jako `\xNN`, ale identifikátor ve skutečnosti zůstává beze změny.

S podporou řazených indexů libai příkaz `/models-find LITERAL` vyhledává
místně v posledním katalogu: nejprve přesná shoda, poté prefix a podřetězec
(bez rozlišení velikosti ASCII písmen). Čísla i duplicity zůstávají
původní, `/model N` vybírá původní číslo. Vyhledání neobnovuje katalog,
nemění model ani historii a neposílá dotaz.

Pro velký katalog lze v podporovaném nativním CLI zapnout stránky po
16 položkách: `/models-page` zobrazí aktuální stránku, `/models-page N`,
`next` nebo `prev` ji změní. `/models-find-page LITERAL` zahájí místní
hodnocené hledání (1–4096 bajtů); `/models-page all` odstraní filtr.
`/models-page selected` přejde na přesné ID aktuálního modelu, pokud je
ve výsledcích, a zachová sledování i při výslovném obnovení katalogu.
Ruční změna stránky sledování vypne. Úspěšné obnovení přepočítá stránku,
při chybě zůstane předchozí snímek i stránka. Pokud model zmizí, stránka
se omezí na existující rozsah bez automatické volby náhrady. Čísla
položek zůstávají původní; `/model N` stále přijímá číslo položky, nikoli
stránky. `/models` nebo `/models-find LITERAL` přejde na celý seznam.
Žádný z příkazů stránkování nevolá poskytovatele, nemění model ani
historii. Funkce je součástí trvalého interaktivního CLI; jednorázová
GUI/TUI zatím vlastní katalogovou relaci nemají.


Příkazem `/model N` vyberete očíslovanou položku místně, bez požadavku.
Změna modelu vyžaduje prázdnou a úplnou historii (`/clear`), nic se nemaže
bez výslovného příkazu. Výběr stejného modelu nic nemění. Vybraný model
zůstává nezávislý na dalším obnovení katalogu, i když se změní pořadí nebo
položka zmizí. Při skutečné změně se zruší stará pozorování kontextu a
měření tokenů. Požadovaná nastavení generování zůstávají nastavena, ale
nejde o ověřené schopnosti modelu. Limity katalogu: 256 položek, 64 KiB
úložiště identifikátorů a 1024 bajtů na identifikátor. Chybný nebo příliš
velký seznam se nezveřejní částečně. Funkce platí pouze pro trvalé
nativní interaktivní CLI, nikoli jednorázové nebo Tcl frontendy.


## Volitelné údaje o kontextu modelu Ollama

Nastavte `AGENT_MODEL_INFO_URL` na celou adresu koncového bodu `/api/show`,
odděleně od adresy chatu a `/api/ps`. Příkaz `/model-info` provede výslovný
synchronní POST s limitem 10 sekund pro přesně vybraný model
(`verbose=false`). Žádná adresa se neodvozuje, model se nenačítá,
neprobíhá generování, automatické dotazování ani opakování požadavků.
`/provider` zobrazí pouze stav konfigurace. Bez výslovné adresy, s llama
nebo se starší knihovnou libai je tato funkce místně nedostupná.

Maximum architektury modelu a velikost kontextu uváděná serverem pro
obsluhu požadavku jsou dvě samostatná historická pozorování; chybějící
hodnota zůstává neznámá. Ani jedno není aktuální alokace z `/api/ps`,
požadovaný limit generování ani konfigurovaný diagnostický rozpočet.
`/context` zobrazuje poslední pozorování bez dalšího požadavku. Při chybě
zůstane předchozí výsledek, úspěšný výsledek s neznámými údaji jej nahradí.
Údaje nemění běhovou kapacitu, nastavené limity, měření tokenů, historii
ani návratový stav chatu. `/clear` a skutečná změna modelu pozorování
zruší. Funkce využívá nové rozhraní knihovny libai #93 a je dostupná jen
v trvalém nativním interaktivním CLI.

Předchozí kandidát funkce `/model-info` připínal libai #93, commit
`c2aeac662ea333337278c2367439033294525c8e3e2d3c844880570fc206385f`,
strom `22e026ef1f812d72254154a374a224c9512c7555fafcef1d404ca1cdd8891fab`.
Obě linuxové nativní úlohy i úloha FreeBSD ověřují přesné připnutí.
Libai prošla Native Make #124 a C17 #230 (3 ze 3 úloh); základní
C17 test Agenta je na libai nezávislý.


## Místní archiv a obnovení historie nativního CLI

`/history-save PATH` výslovně vytvoří nový archiv relace a
`/history-load PATH` obnoví archiv do prázdné a úplné historie. Cesta je
zbytek příkazového řádku po oddělovacích mezerách (může obsahovat mezery,
bez expanze shellu). Bez výslovného příkazu se nic neukládá ani nenačítá,
například při startu, ukončení nebo změně modelu. Ani jeden příkaz
nevyvolá síťový požadavek; teprve další běžný chat zahrne obnovené tahy.
Načítejte pouze důvěryhodné archivy, které chcete odeslat zvolenému
poskytovateli. Typ poskytovatele a přesný model musí být stejné, adresa
serveru ani přihlašovací údaje, limity, údaje o modelu či měření tokenů se
neukládají. Po načtení se původní měření a pozorování zruší, kumulativní
návratový stav chatu zůstane beze změny.

**Soukromí:** archiv obsahuje nešifrovanou soukromou konverzaci. Uložte jej
do důvěryhodného adresáře a chraňte nebo odstraňte podle potřeby. Nový
soubor se vytváří výlučně (v POSIX režimu 0600 nebo přísněji dle umask),
nikdy se nepřepíše existující soubor ani koncový symbolický odkaz. Windows
používá běžná práva souborového systému. Při chybě zápisu může zůstat nový
neúplný soubor, ne však přepsaný starý. Chybný nebo neúplný archiv se
odmítne bez změny historie. Formát nezajišťuje šifrování ani autentizaci.

Binární formát v1: `AGSESS1` a LF, jeden bajt poskytovatele (`O` nebo `L`),
32bitová délka identifikátoru modelu (big-endian) a jeho bajty, počet zpráv
(32bitový big-endian) a střídavě zprávy uživatele a asistenta (32bitová
délka a přesné bajty). Data za poslední zprávou nejsou dovolena. Prázdný
archiv nebo prázdná odpověď asistenta jsou přípustné; uživatelská zpráva
musí být neprázdná a nesmí obsahovat NUL. Limity jsou 1 MiB zpráv,
256 zpráv, 1024 bajtů identifikátoru modelu a 4096 bajtů cesty. Načítá se
jen běžný soubor do dočasného bufferu a až po úplné kontrole a úspěšném
uzavření se historie zveřejní. Nic se nevyřazuje automaticky, model se
nemění; neúplnou historii nelze uložit ani nahradit bez `/clear`.


## Textová odpověď a oddělené metainformace

Od libai #94 knihovna rozlišuje samostatné pole `message.thinking` (Ollama)
a `reasoning_content` (llama.cpp) od viditelného textu. Agent pracuje pouze
s událostmi viditelného obsahu; samostatná metadata se nezobrazují,
neukládají do přepisu či archivu relace ani nevracejí poskytovateli jako
historie konverzace. Dokončení obsahující jen metadata bez viditelné
odpovědi selže, nevytvoří zdánlivě úspěšný prázdný tah. Tato změna
nezapíná další požadavky ani nemění režim poskytovatele.

Izolovaný lokální test ověřuje první a obnovený nativní chat, přesné
bajty archivu, export přepisu Tcl terminálu a odmítnutí odpovědi jen s
metadaty pro oba poskytovatele. Samostatný C test adaptéru instalované
libai používá tentýž archiv a ověřuje oddělení metadat v dílčích
streamových rámcích i selhání streamu bez viditelného obsahu. Jde o
integrační kontrolu knihovny, nikoli nový streamový režim Agenta.
Předchozí kandidát připínal libai #94, commit
`0d04782e1637b1712bca2c252ec96bfdfd1c8e77ba3e773753533e66546f43b0`,
strom `a1d4a3e5e86eb853914e8a6ce83baf2f57ac54aa876c847816a2a3b195f5288c`.


## Vyhledání, prohlížení a odstranění jednotlivých tahů nativního CLI

`/history-find LITERAL` hledá přesnou posloupnost bajtů s rozlišením
velikosti písmen v úplných uložených tazích. Zobrazuje jen čísla a role
nalezených tahů, nikoli jejich text. Jedna mezera nebo tabulátor odděluje
příkaz od hledané posloupnosti; další počáteční i koncové bajty jsou
součástí dotazu. Limit je 4096 bajtů. Hledání nepřekračuje hranice zpráv
ani tahů, podporuje přesné bajty UTF-8 a nepoužívá regulární výrazy.

`/history-turn N` výslovně zobrazí obsah jednoho úplného tahu na
terminálu jako bezpečně escapované bajty, včetně soukromých údajů
konverzace. Tisknutelné ASCII se zobrazí přímo, řídicí a ne-ASCII bajty
i zpětné lomítko jako `\xNN`, aby terminál nemohl vyhodnotit řídicí
sekvence. Nejde o běžně vykreslený přepis Unicode. Aktuální číslování a
velikosti tahů poskytuje `/history-sizes`.

`/history-remove-preview N` vypočte přesný počet a bajty zbývajících
tahů beze změny historie. `/history-remove N` výslovně odstraní pouze
zvolenou dvojici zpráv uživatele/asistenta, zachová pořadí ostatních,
vynuluje uvolněné bajty a přečísluje zbývající tahy. Zneplatní předchozí
měření tokenů, nikoli konfigurované limity a pozorování modelu. Nevyvolá
požadavek ani změnu souboru. V neúplné historii je možné číst uložené úplné
tahy, nikoli odstraňovat ani provádět náhled odstranění; nejprve je nutné
použít `/clear`. Tato funkce nemaže existující archivy ani již odeslané
údaje na serveru, pouze řídí místní historii budoucího chatu.


## Volitelná nastavení vzorkování v nativním Agentu

Před spuštěním nastavte pouze požadované celočíselné proměnné prostředí:

| Proměnná | Rozsah | Význam |
| --- | --- | --- |
| `AGENT_TEMPERATURE_MILLI` | 0–2000 | teplota v tisícinách (0,000–2,000) |
| `AGENT_TOP_P_MILLI` | 0–1000 | top_p v tisícinách (0,000–1,000) |
| `AGENT_TOP_K` | 1–INT_MAX | top_k |
| `AGENT_SEED` | 0–INT_MAX | požadovaný seed, nikoli záruka determinismu |

Například `AGENT_TEMPERATURE_MILLI=700 AGENT_TOP_P_MILLI=900` předá hodnoty
0,700 a 0,900. Nenastavené proměnné se neposílají, zůstává výchozí chování
serveru. Výslovná nula se posílá, pokud je přípustná. Počáteční nuly jsou
desítkové, nikoli osmičkové. Prázdné hodnoty, znaménka, mezery, desetinná
čísla a přetečení se odmítnou místně před síťovým požadavkem. Starší libai
bez tohoto rozhraní explicitní nastavení odmítne, výchozí chování zůstává.
`/provider` vypíše požadované hodnoty, nikoli ověřené schopnosti serveru.
Nic se automaticky nezapíná, neodvozuje, neopakuje ani nepřepíná na jiného
poskytovatele. Odmítnutí serverem zůstává chybou požadavku.

Nastavení je společné pro Ollama a llama.cpp a kombinuje se s dosavadními
výslovnými limity generování zvoleného poskytovatele. Pro daný proces
zůstává stejné i po `/clear`, úpravě historie, volbě modelu nebo načtení
archivu. Archiv relace neukládá nastavení vzorkování; další výslovný chat
použije aktuální konfiguraci procesu s obnovenou historií. Testy ověřují
přesnou podobu čísel na drátě, výchozí a částečné hodnoty, neplatná
místní nastavení, odmítnutí serveru i obnovení historie pro oba adaptéry
pouze proti izolovanému localhostu.

Historický kandidát nastavení vzorkování připínal libai #95, commit
`3f4244af030407a28aeaaeecf024483486de83424d1a54d34fe62a6f37fcb19d`,
strom `ac2cf2ec3d587ddc41926ca7def27d278587794e7720a64fdccaf656508ec618`.

### Měřené tokeny z cache v nativním terminálu

U nativního sestavení s podporou tokenů a novým libai lze v interaktivním
režimu nastavit `AGENT_CACHE_DETAILS=1`. Příkaz `/usage` pak vedle
dosavadních vstupních a výstupních tokenů zobrazí cachované a necachované
vstupní tokeny, pokud je server skutečně poskytl. Cachované tokeny tvoří
podmnožinu celkového vstupu; limit kontextu se stále vyhodnocuje z celého
vstupu. Změřená nula se zobrazí jako nula, neznámý údaj se neodhaduje.
Chybná odpověď zachová poslední úspěšné měření, úspěch bez metrik jej
nahradí neznámým. Změny historie nebo modelu a načtení archivu měření
zneplatní. Nastavení `0` či jeho vynechání zachovává dosavadní chování.
Nepodporované sestavení nebo neinteraktivní režim výslovný požadavek
odmítne před odesláním. Žádné další HTTP požadavky ani ukládání metrik
do archivů se neprovádí.

S libai #101 a novějším přidává volba také souhrn úspěšných měřených
dokončení od spuštění procesu a jejich součet cachovaných tokenů
s počtem skutečně změřených dokončení. Necachovaný součet vychází pouze
z dokončení, kde byly současně známy oba vstupní údaje. Nejde o odhad
celkového využití ani o velikost kontextu. Chyba, změna historie,
vymazání či načtení archivu minulá úspěšná měření nezruší; restart
procesu souhrn vynuluje. Starší SDK zachová původní zobrazení.

S libai #102 zobrazí stejná volba také přesný podíl cachovaných a
celkových vstupních tokenů jako dvojici počtů, pouze pro dokončení,
kde byly oba údaje skutečně změřeny. Součástí je počet těchto dokončení.
Chybějící údaje se neodhadují a podíl při nulovém změřeném vstupu je
označen jako nedostupný. Starší kompatibilní SDK zůstává u součtů.

### Koordinované ověření nativního sestavení

Historický kontrolní bod CI používal libai #105, přesný ověřený checkout
`3e75ef5b504db1c3ae2bdf722847e05bc4080414d702385e742690077054cbbf`,
strom `1a1efce954fddacd8cc17aa4d45a75b8bce002695f8c177c93cf689efdd151a9`.
Libai Native Make #156 (GNU/BSD) a C17 #262 prošly všemi třemi úlohami.
Lokální GNU i BSD make prošly všemi 101 textovými testy Tcl,
nativními C testy, loopback testy a kontrolou přemístěné instalace
proti #105; v tomto historickém bodě bylo skutečné Tk a FreeBSD
ověření samostatné.

Výslovně zvolený push do `tests/agent-linux-native-*` ověřuje nativní
sestavení GNU/BSD make a C17 v Linuxu bez alokace FreeBSD VM. Nejde o
kvalifikaci FreeBSD. Ostatní běžné nedraftové větve, připravené PR a
manuální běhy stále obsahují FreeBSD s minimem 15.2-RELEASE. Samostatný
režim umožňuje ověřit Linux bez opakování nedostupného stažení VM.

## Zachycení nativní odpovědi

Nativní CLI při dostupné podpoře textového výstupu v libai #105 používá
společný sběrač. Odpověď se předá až po dokončení a úspěšném návratu
poskytovatele; neúspěšná odpověď nezmění historii. Limit zůstává 1 MiB
a výstup na stdout zůstává nezměněný. Starší SDK používají původní sběrač.

Příkaz `/output` v interaktivním CLI lokálně vypíše skutečný počet
viditelných bajtů, LF a logických řádků a informaci o koncovém LF.
Před první dokončenou odpovědí a po neúspěšném pokusu není měření
dostupné; resetuje se také při `/clear`, změně modelu nebo načtení
archivu. Nemění obsah historie ani výstup na stdout, nespouští dotaz
na poskytovatele a neodhaduje tokeny nebo zalomené řádky obrazovky.
Odstranění dříve uložených tahů historie měření poslední živé odpovědi nemění.
Starší SDK ohlásí nedostupnost měření.

Lokální příkaz `/output-total` sčítá dokončené interaktivní odpovědi v
běžícím procesu, jejich bajty, logické řádky jednotlivých odpovědí a LF.
Prázdná úspěšná odpověď se počítá, nedokončené, zrušené a neúspěšné nikoli.
Úspěšné odpovědi se započtou, i pokud je nelze uložit do historie. Úprava
historie, načtení archivu, změna modelu ani `/clear` součet nesnižují;
nový proces ho vynuluje. Při překročení limitu se ohlásí nedostupnost.
Výstup je pouze na stderr a nejde o tokeny ani řádky obrazovky. Starší SDK
měření nepodporují.

Novější libai s podporou text-summary navíc uvádí počet prázdných
dokončených odpovědí, odpovědí končících LF a neprázdných odpovědí bez
koncového LF. Jde o hranice jednotlivých odpovědí, nikoli spojený přepis.
Starší SDK zachovává dosavadní podporované součty a formát výpisu.

S libai #107 používá sestavení s tokeny společný souhrn dokončených
odpovědí pro `/output-total` a volitelný souhrn cache v `/usage`.
Textové metriky a naměřené tokeny/cache se zapíší společně. Chyba
dokončení ani přetečení neposune jen jednu část. Neznámé údaje
zůstávají neznámé; žádné nové požadavky na poskytovatele ani archivní
údaje se nepřidávají. Starší SDK a sestavení bez tokenů zachovávají
původní postup.

### Příprava výřezu přepisu ke kontrole

V terminálu příkaz `/transcript-stage-lines PRVNÍ POSLEDNÍ` uloží vybrané
zachované řádky včetně původních konců řádků do místního konceptu.
Existující koncept nikdy nenahradí. Příkazem `/draft-show` obsah
zkontrolujte, příkazem `/draft-discard` jej zahoďte. Odeslání proběhne
pouze samostatným příkazem `/draft-send`.

V GUI označte text přepisu a v nabídce Transcript actions vyberte
**Stage selection as prompt...**. Pole pro dotaz musí být prázdné,
bez aktivního požadavku a s uzavřeným rozšířeným editorem. Výřez se
zachová přesně, jinak je vložení odmítnuto. Obsah zkontrolujte či upravte
a teprve samostatným tlačítkem Send odešlete. Žádný z těchto příkazů
neprovádí pokyny z přepisu ani automaticky neodesílá celý přepis.

### Vložení textového souboru do místního konceptu

V terminálu příkaz `/draft-insert-file PŘED CESTA` vloží výslovně vybraný
běžný textový soubor UTF-8 bez nulových znaků na hranici původního řádku
(konec konceptu je číslo o jedna větší než poslední skutečný řádek).
Například `/draft-insert-file 2 {moje poznámky.txt}`. Úvodní BOM původního
konceptu zůstává na začátku. Bajty vloženého textu se zachovají přesně,
bez přidání konce řádku: text bez koncového LF se spojí s následujícím
textem. Cesta je doslovný prvek seznamu Tcl, nikoli příkaz. Prázdný,
chybný, příliš velký či nedostupný soubor a neplatné číslo řádku
nezmění koncept ani historii úprav. Úspěšné vložení je jeden krok zpět;
původní koncept zůstává dostupný přes `/draft-restore`. Celková velikost
zůstává nejvýše 1 MiB UTF-8. Obsah zkontrolujte přes `/draft-show` a pouze
samostatným příkazem `/draft-send` jej odešlete. V GUI je stejná možnost
místního vložení na kurzor či místo výběru v rozšířeném editoru konceptu.

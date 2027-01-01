# Arcane — i flussi principali

Ogni flusso segue un'azione dall'input all'effetto, nominando i tipi che se ne occupano. I dettagli e le regole di ogni passo sono nella sezione dell'area in [architecture.md](architecture.md); come costruire un pezzo nuovo è in [conventions.md](../working-on-it/conventions.md). Se un flusso cambia, il suo schema si aggiorna nello stesso commit.

These flows describe the Mac. On PC, the [companion protocol](pc-protocol.md) follows the steps from the Tauri window through library queries and launch plans. The Rust host, not the companion, starts and observes the game.

On PC, refreshing the library shows the result and announces it without taking focus. In a file or folder picker, **Up one folder** shows the parent and focuses the folder you left if it is still listed.

On iPhone and iPad, `OortRootView` opens Home, Library, Controllers and Settings over `ShellHostModel`. Adding a game opens the framework picker; the host checks the selection and refreshes the local catalog. On **Play**, the host resolves the game and its data, prepares an `EngineLaunchPlan` and passes it to the app launcher. A refusal stays in the library with its reason.

On [Android](../../android/README.md), `MainActivity` refreshes the installed-game list on return. `AppState` keeps selection by package name when the library changes, filters the visible games for search and favourites, and restores the route and focus when Android recreates the activity. Play hands off to the installed app; that app keeps its own saves.

With the same-key [synthetic cloud companion](phone-library.md), **Settings → Integrations** opens the test library, which starts off. Once a test code is entered, **On this device / Cloud** sits above the local header and its favourites, search and sort controls. Switching sides preserves the local query and focused package; a cloud title keeps its own focus when the remote list changes.
The synthetic installer checks shared files before requesting an Android install. It completes the receipt only after the final files are read back; a conflict leaves the previous receipt and the downloaded source available.

- [1. Avvio dell'app](#1-avvio-dellapp)
- [2. Dal disco alla libreria](#2-dal-disco-alla-libreria)
- [3. Play di un gioco Switch (nxnative)](#3-play-di-un-gioco-switch-nxnative)
- [4. Play di un gioco Steam](#4-play-di-un-gioco-steam)
- [5. Costruire un gioco Switch (Add Game)](#5-costruire-un-gioco-switch-add-game)
- [6. Importare o ripristinare un salvataggio](#6-importare-o-ripristinare-un-salvataggio)
- [7. Installare una mod](#7-installare-una-mod)
- [8. Cambiare un'impostazione](#8-cambiare-unimpostazione)
- [9. Aggiornare l'app](#9-aggiornare-lapp)
- [10. Preparare il DMG](#10-preparare-il-dmg)

## 1. Avvio dell'app

```mermaid
flowchart TD
    A["NXLibraryApp (@main)"] --> B["DevelopmentStartupView<br/>AppData.prepare: profilo release o Dev<br/>release: copia della vecchia cartella, poi riparazione unica dei percorsi"]
    B --> C["AppSettingsStore · lingua (AppLocalization)<br/>LaunchReveal: finestra pronta, poi fullscreen"]
    C --> D["CatalogStore legge catalog.json<br/>Se manca: converte il file legacy, adattando in memoria i percorsi della copia"]
    D -->|"archivio danneggiato"| R["Recupero esplicito: Retry / ripristino backup"]
    D -->|"catalogo valido, legacy modificato"| L["Scelta Keep Arcane’s library"]
    L --> LA["Rivalida impronte → archivia catalogo, backup e legacy<br/>Mantieni i giochi Arcane e riconosci la base legacy"]
    LA --> D
    D --> E["AppShellState risolve il profilo di avvio e prepara coordinatore, router, tema"]
    E --> F["AppShellView: AppViewModel, store, monitor, updater"]
    F --> G{"Primo avvio completato?<br/>(FirstRunSetup)"}
    G -->|"no"| H["Tour: lingua → controller → profilo → giochi locali<br/>→ servizi facoltativi → aspetto e suono"]
    G -->|"sì"| I["Novità 0.4.0 una volta<br/>altrimenti home scelta"]
    H --> K["Prima home Spotlight: moonlight condiviso → entrata<br/>Entrance animation; niente volo con Riduci movimento"]
    I --> K
    F --> J["In background: recuperi dei salvataggi, installazioni in attesa,<br/>scansione Steam se attivo, controllo engine se attivo, aggiornamenti;<br/>avviso se la copia è temporanea (App Translocation)"]
    P["GameController · ripiego HID 0x3F / 0x30"] --> Q["GameControllerService → GamepadLayout<br/>Pulsante + gesto + contesto → GamepadAction"]
    Q --> F
```

Punti fissi:
- Gli store si costruiscono una volta sola, prima della shell.
- Un archivio illeggibile non diventa mai una libreria vuota.
- La riparazione dei percorsi non ferma l'avvio: se non può scrivere, riprova al successivo.
- Prima di aprire la shell, la copia lascia le installazioni in attesa della vecchia libreria alla versione precedente, anche con lo staging su disco esterno. L’avviso nomina la versione da aprire (Oort NX 0.3.0 o precedente) e la cartella dei suoi dati, con Show in Finder; le installazioni del profilo nuovo restano disponibili.
- La Dev scrive solo nel proprio profilo. Al primo avvio offre una copia selettiva della libreria stabile, senza intervenire sulla sorgente.
- Il tour riprende al passo salvato. L'elenco locale non installa nulla; i servizi si configurano separatamente. Gli strumenti Switch si preparano solo attraverso il controllo dei requisiti, ciascuno con una conferma.
- La scelta Steam del primo Setup resta salvata anche alla chiusura; lettura e attivazione usano la cartella scelta nella fonte. La scansione non sceglie Steam e Open library conserva la fonte in assenza di scelta. Una lettura incompleta offre Retry, senza dichiarare la libreria vuota.
- Riprendendo un Setup precedente, il vecchio Steam acceso non basta per attivare una fonte spenta: occorre sceglierlo sulla prima pagina o in Settings. Una fonte già attiva rimane visibile in assenza di una scelta contraria.
- Se il file delle chiavi viene rifiutato in Get ready, il motivo compare sulla scheda Chiavi, dalla quale si può riprovare senza chiudere un dialogo. Nel tour, la riga Chiavi della pagina dei giochi mostra allo stesso modo il motivo, o le generazioni importate.
- Nella pagina dei giochi, **Continue without waiting** passa alla pagina successiva senza aggiungere giochi.
- In Get ready ogni scheda non pronta porta a un'azione: scaricare, aprire Xcode o l'App Store, mostrare la cartella del motore, autorizzare le build non testate (con conferma) o scaricare di nuovo Oort NX. Un'installazione fallita dice la causa e A riprova.
- La cartella Game files ricordata resta una preferenza del selettore: l'avvio non ne enumera i sorgenti.
- La shell riceve gli stessi comandi dal profilo esteso GameController o da un pad HID Nintendo. Un pad dichiarato compatibile da macOS attende fino a due secondi prima del ripiego a HID, anche se un altro controller è già attivo.
- Menu e dialoghi nativi hanno precedenza sul routing della shell: `nativeDialogOwnsInput` ferma i comandi del controller anche se un benvenuto, Setup o dialogo dell'app è già aperto sotto.
- Nelle conferme Selene a due risposte, Annulla è a sinistra e l'azione a destra. Quando la disconnessione Drive offre tre risposte, l'azione distruttiva sta a sinistra, poi Annulla e l'azione che conserva il client. A attiva la scelta a fuoco e B annulla; l'aiuto e gli avvisi del livello coperto lasciano il posto al dialogo.

## 2. Dal disco alla libreria

Nella Collection vuota, Sinistra e Destra scelgono tra Add game e Import existing builds. A o Invio attiva la scelta; entrambi i pulsanti restano cliccabili.

```mermaid
flowchart TD
    subgraph NX["Switch (nxnative)"]
        N1["Cartella Game apps"] --> N2["ImportService<br/>DMTitleID o org.nxnative.*"]
        N2 --> N3["NXNativeLibraryMerge<br/>conserva impostazioni, preferiti, build"]
    end
    subgraph ST["Steam"]
        S1["libraryfolders.vdf + manifest"] --> S2["SteamLibrarySource<br/>(worker annullabile, limiti)"]
        S2 --> S3["SteamCatalogReconciler<br/>ticket di revisione e radice"]
        S4["SteamManifestWatcher (FSEvents)"] --> S2
    end
    N3 --> W["CatalogRepository<br/>unico writer di catalog.json"]
    S3 --> W
    W --> P["CatalogLibraryProjection<br/>solo fonti attive"]
    P --> S["Ricerca"]
    P --> H["LibraryQuery ordina i giochi visibili"]
    Q["AppSettings.librarySort"] --> H
    H --> V["Spotlight · Collection"]
```

Punti fissi:
- Una scansione aggiorna solo ciò che ha osservato; un'assenza non cancella nulla.
- Un risultato superato da un cambio di cartella o di fonte non si applica.

I titoli importati dal cloud compaiono in Spotlight e Collection. **Download** accoda il ripristino e lo spazio viene verificato durante il trasferimento. Il colore sale dal fondo della copertina con un'onda calma, anche se i byte arrivano a raffiche; il testo conserva la percentuale reale. Senza totale la copertina resta grigia. In pausa o senza nuovi dati il fronte termina la salita già acquisita e si calma. Quando il download è completo, sale fino in cima e la linea si dissolve; solo dopo il successo i punti formano brevemente il segno Oort. Con Riduci movimento il colore e il segno appaiono in dissolvenza senza spostarsi. Il pulsante tondo in Details apre il pannello Cloud library, da cui si può annullare o riprovare.

**Collegare un’app Mac.** In Settings → Integrations → Mac apps si aprono le impostazioni esistenti; lì o nel menu macOS Game, **Add an app…** sceglie un `.app`. Spotlight e Collection accettano anche un `.app` trascinato se il catalogo lo convalida. Play consegna l’app verificata a macOS, senza tempo di gioco. Se il percorso non corrisponde più, **Locate the app…** ricollega l’app originale senza cambiare la tessera. **Tile options** cambia l’immagine di Oort o rimuove la tessera, senza toccare l’app.

## 3. Play di un gioco Switch (nxnative)

```mermaid
flowchart TD
    A["Play (libreria, scheda, Opzioni o menu)"] --> S["AppViewModel.play → engine.play"]
    S --> B["NXNativePlayAdapter"]
    B --> C{"Possibile ora?"}
    C -->|"lock locale del motore già in uso"| L0["Avviso: chiudi il programma e riprova"]
    C -->|"operazione sui salvataggi o recupero"| X["Attesa / spiegazione"]
    C -->|"icona in firma"| Y["Dialogo Preparing (IconLaunchWait)"]
    C -->|"sì"| V["Risolvi Play together e adattatore"]
    V -->|"VPN non disponibile"| W["Conferma o annulla il lancio sulla rete locale"]
    W -->|"conferma"| E5
    V -->|"nessun avviso"| E5{"Due giocatori o più, ciascuno con una manetta?"}
    E5 -->|"sì"| E6["Chi gioca a…?: Gioca o Indietro"]
    E6 -->|"Gioca"| T
    E5 -->|"no"| T{"C'è una manetta da presentare?"}
    T -->|"sì"| U["I tuoi pulsanti: Gioca o Indietro"]
    U -->|"Gioca"| D
    T -->|"no"| D["SaveOperationGate: lease del titolo"]
    D --> N{"La build offre Nextendo ed è la scelta effettiva?"}
    N -->|"sì"| P{"Client ID valido e sessione verificata entro 4 s?"}
    P -->|"no, errore o nessuna risposta"| Q["DM_NETWORK=offline e una riga in Attività"]
    Q --> E
    P -->|"sì: aggiunge solo il client ID pubblico"| E
    N -->|"no"| E["LauncherSettings migra launcher.json<br/>oppure LaunchService aggiorna env.txt"]
    E --> F["CloudSavesPreferences applica la scelta cloud<br/>se la cartella non è disponibile, toglie quella vecchia"]
    F --> M["ModStore riconcilia le cartelle prima di Play"]
    F -->|"preferenza non salvata"| X
    M --> O["GameOverlayLaunch: palette e dati locali<br/>snapshot temporaneo del profilo se il dmhost lo dichiara"]
    O --> G["Riserva prima della consegna → LaunchService"]
    G -->|"apertura attribuita"| H["LaunchCoverWindow + LaunchMotion<br/>finché LaunchReadinessProbe vede una finestra"]
    G -->|"app raggiunta, non attribuita"| R["Primo piano, nessuna sessione"]
    H --> I["RunningGameMonitor · PlaySessionStore (heartbeat)"]
    I -->|"Home → Back to console mode (build compatibile)"| PZ["Notifica del PID di dmhost → Arcane davanti nella schermata corrente"]
    PZ -->|"Pulsante Resume → richiesta e attivazione"| I
    PZ -->|"Close Game → richiesta, SIGTERM dopo 5 s se serve"| J
    PZ -->|"Uscita del processo mentre è in pausa"| J
    I --> J["Fine: snapshot rimosso, sessione salvata → SessionCard<br/>GameFocus/LibraryWindow riportano la libreria davanti"]
    J --> K["Dopo la chiusura: icone, installazioni in attesa"]
    J --> L["Pilota obiettivi: leggi il salvataggio confermato<br/>registra per profilo → toast al ritorno, snapshot al prossimo Play"]
```

Play applica la scelta per gioco o il default globale. In Local usa l'adattatore VPN scelto o, se l'utente conferma l'avviso, la rete locale; il lancio non modifica le scelte salvate. I parametri espliciti di `env.txt` mantengono la precedenza.

Il registro della Console distingue la preparazione, il controllo dei lock del motore, la guardia dei salvataggi di Oort, Nextendo con ripiego offline, la consegna a macOS e l'attesa della finestra. Un lock di invio cloud è segnalato senza attribuire a Oort il tempo di attesa del motore; un lock di gioco concorrente chiude il tentativo prima della consegna. Riprendere un gioco già aperto non registra una nuova finestra. Il tempo della prima immagine e la cadenza non sono osservati da Oort.

Dopo lo scambio dell’app, la firma dell’icona, la conferma VPN, la carta dei giocatori o quella dei pulsanti, Play continua solo se il profilo iniziale è ancora attivo e sbloccato. Controlla l’installazione attuale e restituisce l’esito all’osservatore iniziale.
Se l’installazione cloud fallisce, viene annullata o torna in coda, Play è rifiutato senza aprire l’app precedente.

La carta **Chi gioca a…?** viene dopo i rifiuti dei salvataggi e la conferma VPN, a ogni Play di un gioco Switch con almeno due giocatori che hanno una manetta. Una riga per giocatore, in ordine di numero, e una frase per il giocatore 1: deve premere per primo nel gioco. A, Invio o Menu gioca, B torna senza avviare; Su/Giù scorre le righe che non entrano. Con una sola manetta, tutte le manette sul giocatore 1 o un piano illeggibile, la carta non appare.

Con la tastiera come giocatore 1 da sola, i giocatori della carta partono dal 2 e la frase manca: il giocatore 1 è già la tastiera.

Nel gioco il giocatore 1 è chi preme per primo, anche se Oort gli dà un altro numero o se il gioco ha una propria scelta per le manette. Questa regola è letta nel codice del motore, non provata in un gioco. La frase manca quando il motore del gioco non sa aspettare la pressione o quando resta un solo giocatore.

Se il giocatore 1 è un ospite, la frase non ha un nome: «Premi un pulsante prima degli altri nel gioco: sarai il giocatore 1.»

Il gioco riceve i giocatori mostrati, nello stesso ordine, e il piano comune di Giocatori resta com'era. Una manetta che si stacca a carta aperta perde la sua riga; se ne resta una, Gioca funziona ancora.

La carta **I tuoi pulsanti** viene dopo quella dei giocatori, di cui riprende numeri e nomi, e prima del lease dei salvataggi. Una manetta Xbox o PlayStation non ancora presentata per quel gioco apre la carta; una Switch Pro da sola non ne ha bisogno. Con più manette riconosciute, Y o le spalle passano tra i giocatori (Y, Q ed E sulla tastiera); Sinistra/Destra sceglie Gioca o Non mostrare più, A/Invio conferma e B/Esc torna senza avviare. Non mostrare più vale per quel modello in ogni gioco; se altri modelli devono ancora vedere la carta, il prossimo prende il focus. Un dialogo già visibile resta davanti; l'avviso del lancio attende la fine della carta e della schermata d'avvio.

Se il testo non entra, Su/Giù o il gesto di scorrimento muovono la parte da leggere. Le azioni della carta e le indicazioni in basso restano visibili.

Se l’app non c’è più al momento di Play, la voce passa ad app mancante e l’avviso dice il passo successivo: con i file del gioco sul Mac, compilarla di nuovo; senza, rimetterla nella sua cartella o ritrovare i file in Options → All settings → Mac app. Da quel momento il pulsante principale è Build se i file sono qui, Download app se l’app è nel cloud, e Attach sources quando nulla permette di giocare. Lo stesso passo vale per A su Spotlight, Details e Collection; con il gate Metal che rifiuta le build, Build apre Settings → Engine.

Per Switch e Steam, un errore di lettura dello storico o dei suoi totali non impedisce di giocare. Le sessioni nuove restano in memoria, senza sostituire i file su disco. Il salvataggio pubblica insieme le sessioni recenti e i totali archiviati; i vecchi file separati restano intatti.

Prima di aprire il bundle, Oort NX risolve lo schermo soltanto se il `dmhost` installato legge `DM_SCREEN`. Una scelta esplicita non collegata usa lo schermo della finestra di Oort NX. Se `env.txt` dichiara `DM_SCREEN`, il lanciatore non imposta la variabile. Il lancio unisce le scelte esplicite ai soli valori di ambiente autorizzati; il pannello dei salvataggi usa lo stesso filtro.

Su un host compatibile, se il gioco chiede più giocatori di quelli presenti, la scheda sopra il gioco usa la lingua di Oort NX. Un testo corrispondente in `env.txt` prevale. Un tasto sulla seconda manetta la aggiunge; quando il gioco chiede esattamente due giocatori, la scheda si chiude appena entra il secondo. B o Esc annulla se la scheda è ancora aperta.

## 4. Play di un gioco Steam

```mermaid
flowchart TD
    A["Play (libreria, Opzioni o menu)"] --> S["AppViewModel.play → engine.play"]
    S --> B["SteamPlayCoordinator"]
    B --> K["LaunchCoverWindow<br/>ripiego entro 1 s se il pannello manca"]
    K --> C["steam://run/AppID al client di Valve"]
    C --> D["SteamPlayState / SteamBackgroundLaunch<br/>attesa del processo del gioco"]
    D -->|"Domanda effettiva o scadenza"| Q["La schermata lascia spazio a Steam"]
    D --> E["LaunchCoverWindow finché il gioco disegna"]
    E --> F["PlaySessionStore registra la sessione reale"]
    F --> G["Fine: SessionCard · SteamReturnFocus"]
    G --> H["SteamPlaytimeSync rilegge le ore da localconfig.vdf"]
```

Arcane legge le domande dal log di Steam. Durante `ShowInterstitials` l'attesa prosegue e il client può aprire le sue finestre dietro la schermata. Arcane non scrive mai i file di Steam e non apre l'app del gioco direttamente. Dettagli in [steam.md](steam.md).

Se Oort perde il primo piano, la schermata d'attesa offre il clic per chiudere anche con i suggerimenti spenti, dopo il ritardo già previsto da `LaunchExit`. Vale anche per gli avvii Switch.

Nella pagina Spotlight di un titolo Steam, Giù porta anche a **More like this** quando la fascia è presente. Invio, A o doppio clic selezionano la copertina sulla riga della libreria. Se il filtro la esclude, la libreria passa a **All games** come per Switch.

## 5. Costruire un gioco Switch (Add Game)

**Ordinare i file prima del porting.** Libreria → Sort incoming files (anche da Spotlight) mostra i file nella cartella Inbox configurata e quelli trascinati. Per non controllare la cartella né mostrare gli ingressi all'Inbox, disattivare Sort incoming files in Settings → Switch. Arcane legge i metadati senza estrarre il gioco e mostra il nuovo nome e il percorso per ogni file. Si conferma una riga o l'intero gruppo pronto, inclusi i duplicati indicati. Se **Game files** non è la radice attesa, il triage è in sola lettura finché non si conferma la correzione. Arcane copia in una cartella temporanea sul volume di destinazione, verifica dimensione e SHA-256, pubblica senza sostituire e usa il catalogo delle sorgenti per verificare il ritrovamento. Solo allora sposta l'originale nel Cestino; un file ambiguo, non verificato o collegato durante il triage rimane al suo posto. Questo passaggio non aggiunge un'app alla libreria e non avvia il porting.

**Rimuovere un gioco o le sue sorgenti.** Chiudi il gioco e non avviarlo da Finder durante la rimozione. Se non ci sono file da spostare, Oort NX salva solo il catalogo. Se ci sono file, verifica che i Cestini dei volumi si possano aprire e sincronizzare e rifiuta più percorsi per lo stesso file prima di scrivere il registro. Poi salva il registro e pubblica il catalogo prima di spostare i file. Un rifiuto o un riavvio prima della fine ripristina i file verificati senza sostituire altri file. Un percorso occupato non impedisce il ripristino degli altri; la scheda torna solo quando tutti gli originali sono al loro posto. Se un volume manca o un percorso è occupato, conserva il registro indicato, ripristina l'accesso e scegli Retry. Non usare la 0.3.0 finché il registro è presente: quella versione non può riprenderlo.

Se mancano chiavi valide, la riga del pacchetto invita a importarle prima di poterlo identificare.

**Scegliere file o cartelle.** Il foglio di Oort mostra i luoghi a sinistra e il contenuto filtrato a destra. A apre una cartella o sceglie un file; con la selezione multipla, si conferma l'insieme dal pulsante in basso. B sale o chiude; Y cerca nella cartella. La stessa scelta serve al tour, a Game folders, Inbox, Cloud saves e Keys. Il foglio non apre i file. Se manca un permesso, indica l'impostazione macOS; il selettore nativo resta disponibile da Open in Finder.

**Add Game → Add ported app.** Scegli un bundle locale nel selettore oppure trascina un solo `.app` sulla schermata Add Game. Se la riga è disabilitata, il sottotitolo indica l'operazione in corso. Se il titolo esiste, Replace o Cancel decide se procedere. Una modifica al bundle da sostituire dopo l'anteprima richiede una nuova conferma. Arcane controlla lo spazio, ripara i metadati di trasferimento solo sulla copia e verifica identità e firma prima di pubblicarla in Game apps. La sorgente resta intatta e il titolo compare in libreria.

**Details → Options → All settings → Mac app → Attach sources.** Scegli i file originali o una cartella. La scansione usa le regole di Add Game e rifiuta le sorgenti che non producono un gioco compilabile con lo stesso title ID. Nella stessa pagina, Rebuild (Build se il gioco non ha un'app): l'installazione riuscita sostituisce il bundle esistente, senza inviare nulla al cloud.

```mermaid
flowchart TD
    A["AddGameView: scelta esplicita di file o cartelle<br/>il selettore ricorda Game files"] --> B["SourceCatalog · ExtractedSourceCatalog · NUPSourceCatalog<br/>base, update, DLC"]
    B --> C["SourceSelection: titolo e versioni scelte"]
    C --> D["KeyCheck (se le sorgenti sono cifrate)<br/>NUP: identità programma e capacità del checkout"]
    D --> E["Review: GameAppDestination, GameRuntimeConfig.forReview"]
    E --> ALO["Add to library only: senza la riserva di spazio per compilare"]
    E --> R{"Sorgenti presenti e cache uguale al cloud o locale più recente, se prevista?"}
    R -->|"sorgenti mancanti e disponibili nel cloud"| U["Conferma la dimensione e accoda il download"]
    U -->|"scaricate e verificate"| R
    U -->|"annullato o non riuscito"| P["Nessuna build"]
    R -->|"sorgenti mancanti non scaricabili"| S["Collegare i file originali"]
    R -->|"cache non verificata"| T["Scarica la cache, scegli la copia locale valida se presente oppure conferma una build con cache temporanea"]
    T -->|"scaricata"| R
    T -->|"confermata e sorgenti presenti"| F
    R -->|"sì"| F{"Gate: CompatibilityChecker<br/>Metal certificato o override"}
    F -->|"bloccato"| Z["Spiegazione (ToolchainGateCopy)<br/>Play delle app esistenti resta attivo"]
    F -->|"ok"| G["WorkspaceManager + BuildScratch"]
    G --> N["Porting accettato: richiesta permesso notifiche"]
    N --> H["BuildCommandBuilder → BuildService<br/>processo dell'engine nxnative"]
    H --> I["BuildEventParser → PortingProgress<br/>tile, percentuale, ETA<br/>prewarm senza conteggio: attività e tempo trascorso"]
    H -->|"errore Nextendo"| X["Una riga di avanzamento; stesso comando senza --nextendo"]
    X --> H
    H -->|"Python non parte"| Y["Motivo del fallimento → Open Setup"]
    I --> J["BuildOutputInstaller: verifica la destinazione fissata prima del motore, poi pubblica atomicamente"]
    J -->|"gioco aperto, salvataggi occupati, profili illeggibili o installazione fallita"| K["PendingInstall: conserva il bundle e indica il motivo"]
    J --> L["CatalogRepository: BuildRecord, toolchain"]
    L --> M["AppIconWriter (se c'è un'icona scelta) · notifica"]
```

`BuildCommandBuilder` aggiunge `--nextendo` e l'ID pubblico all'ambiente solo se il checkout dichiara il flag e l'ID è configurato. La sessione serve al Play online, non al porting. Nextendo non è mai necessario per compilare: se il motore si ferma sulla parte Nextendo (rete assente, server muto, patch non verificata), `BuildCommand.retryWithoutNextendo` rilancia una sola volta lo stesso comando senza `--nextendo` né ID; il primo log resta accanto come `<title ID>.nextendo.log` e il gioco si avvia offline o in locale.

Durante un porting, B o Esc nasconde il pannello senza annullare il lavoro. Dopo il completamento o l'annullamento, B o Esc torna a Review se c'è una selezione nel wizard; da un Build o Rebuild aperto direttamente senza bozza, torna alla schermata di partenza.

Da Installazione il porting non è più annullabile, anche dal centro attività.
Per uno spostamento cloud l'annullamento resta disponibile fino alla fine della copia, non durante la chiusura.

Una notifica di compilazione riuscita seleziona subito il gioco in Spotlight. Se Aggiungi gioco o la console copre Spotlight, la selezione si applica al ritorno, anche se è in corso la compilazione di un altro gioco.

**Menu → Centro attività.** La campanella si apre con un clic o con la selezione del menu (Menu sul controller, ⇧⌘K da tastiera). Mostra l'azione e l'oggetto di ogni compilazione, trasferimento o spostamento cloud. Su/Giù sposta il focus; A, Invio o un clic su una riga di compilazione apre Porting. X, Canc o il pulsante tondo ferma il lavoro selezionato o rimuove la singola richiesta in coda; per la compilazione in corso apre prima la domanda **Cancel the build of …?**, con Continue preselezionato. Nei Risultati, Retry (A/Invio) riaccoda lo stesso lavoro; Clear (X/Canc) rimuove la riga; Clear all (A/Invio) rimuove gli esiti senza annullare i lavori. B o Esc torna alla campanella; un clic fuori chiude tutto il menu. Nessuno dei due ferma i lavori.

Se il rimedio di una riga apre le impostazioni dello spazio o della libreria cloud, il Centro attività si chiude e lascia visibile la destinazione.

Con un porting in corso, **Add a game** (menu, palette, card di Spotlight) apre una nuova bozza e Add and port la mette in coda, tornando alla libreria; la compilazione in corso resta in Activity e sulla pillola del suo gioco. Build o Rebuild per un altro gioco accoda la richiesta; ripetere il comando per lo stesso gioco non crea duplicati. In Spotlight e Details la pillola primaria mostra lo stato in coda e diventa Annulla al focus o al passaggio del puntatore; A, Invio o clic rimuove la richiesta senza avviarla. Dalla riga delle copertine in Spotlight, A avvia ancora l'app già installata o porta alle azioni del gioco se manca. Al successo, errore o annullamento del porting attivo parte il primo in attesa e la sua pillola diventa Porting. Un titolo occupato da un trasferimento o da un lease aspetta il rilascio. Una build chiesta mentre l’ambiente non è ancora verificato, o mentre il Mac pulisce lo spazio o aggiorna l’app, va in coda e avvia la verifica; non compare mai «la verifica è ancora in corso». Un rifiuto prima della partenza mostra un avviso con la causa nel titolo e un pulsante che apre Setup, Storage, Game folders, le impostazioni del motore o l’importazione delle chiavi; in coda lo stesso testo e lo stesso pulsante restano sulla pagina del gioco. Dopo un cambio motore, anche se il clone fallisce, il porting in coda torna al controllo dell'ambiente. Al riavvio la compilazione interrotta torna in testa. Se il gioco, i file sorgente o l'app da ricompilare non ci sono più, resta un errore nei Risultati e il lavoro non parte da solo.

**Details o Spotlight → Cloud library.** In Details il primo passo indica Play, Download app, scaricare i file o Build, con luogo dei contenuti e stato della verifica. In coda, in verifica o in attesa la pillola Download diventa uno stato passivo; durante una copia con totale noto, riempimento e byte non si ripetono. In Spotlight la riga sotto i pulsanti indica disponibilità e aggiornamenti. Il pulsante tondo fra Options e Preferiti apre Cloud library; se disattivato, lo sostituisce il link in fondo quando attivo. Avanzate mostra cache, file del gioco, percorsi e aggiornamento dello stato. Al primo invio si scelgono app e cache di compilazione insieme se la cache esiste; altrimenti Send sulla riga dell'app pubblica l'app sola. Durante un invio completo la riga dell'app mostra «App pubblicata · invio della cache…» non appena l'app è disponibile per gli altri Mac.

**Details → Engine.** La data indica il motore con cui è stata compilata l'app installata. Se l'app è più vecchia, la riga dice se si può aggiornare o se prima servono i file del gioco. La copertina segnala solo un aggiornamento fattibile, con precedenza all'azione che serve per giocare. Play non cambia e non parte nessuna ricompilazione automatica.

Send copia file con rclone in una cartella di versione e riusa le copie già ricevute o identiche nella versione precedente. Pubblica un manifest in `<Titolo [ID]>/manifests/` per ogni parte nuova dopo verifica di dimensioni e MD5: prima l'app, poi la cache. Se il titolo cambia nome, Arcane riusa la cartella dallo stesso `[ID]`. Cancel conserva il manifest già pubblicato e i file ricevuti per Retry. Convert to the new format migra una copia `.aar` senza cambiare i file locali. Le versioni precedenti, compresi i `.aar`, non vengono spostate né cancellate.

Con solo una copia cloud dell'app, Download sostituisce il pulsante principale e usa lo stesso ripristino del pannello: riusa i file verificati, ripara l'app e verifica identità e firma prima di riattivare Play. Il download usa Game apps per un titolo importato e non richiede sorgenti, cache o una build. Dal browser si può scaricare `<Nome>.app`, estrarre lo ZIP e usare Add Game → Add ported app. Se la firma resta non valida dopo la riparazione, l'adozione ripiega su una firma ad hoc: se i manifest v2 del titolo esistono, ne richiede uno corrispondente; senza manifest v2 o connessione, l'esito mostra «Content not verified». La terza riga propone Send o Download per le sorgenti mancanti da un lato; con una divergenza non offre azioni.

Durante i trasferimenti dell'app, della cache e dei file del gioco, il colore risale nella copertina. Senza copertina c'è una barra sottile, o il riempimento di Download dove presente e con totale noto; il totale ignoto non produce una percentuale. Fase e byte compaiono in una sola riga. Cancel resta separato dalla misura; la coda e la verifica non sono una pausa. Reduce motion ferma le interpolazioni di avanzamento.

Per un aggiornamento dal riferimento, la riga Cloud mostra i byte da scaricare sul totale. Se un'app è già installata, Download mostra quale bundle Replace sostituisce e dà il focus ad Annulla. Il pannello mostra il percorso dell'app mantenuta e offre Reveal in Finder. Se il manifest di riferimento è irraggiungibile, una copia personale disponibile si scarica con le verifiche normali. Dopo il download di app o cache, se la copia personale è precedente, la riga lo indica e propone Send come azione manuale.

Durante una partita si può inviare la sola app, se le normali regole di invio singolo lo consentono, e scaricarla dalla libreria personale o dal riferimento. Download resta pieno con «Pronta» dopo la verifica e il pannello Cloud e il centro attività mostrano «Aggiornamento pronto · si applica quando chiudi il gioco». Arcane applica la copia alla chiusura del gioco, anche se aperto dal Finder. Play aspetta se lo scambio è già in corso. Cache, Rebuild e Free up space richiedono il gioco chiuso.

Durante la verifica, la riga Rebuild mostra una barra Selene; un clic, A o Invio sulla riga oppure B/Esc con la riga selezionata annulla la verifica. Se l'inventario dei metadati conferma che l'ultima compilazione riuscita ha scritto la cache locale dopo il manifest, Rebuild la riusa senza calcolarne l'hash. Se un download lascia una cache parziale verificata, si può riprendere Download o lasciare che la build rigeneri il resto.

Se le copie differiscono e la data non dimostra che quella locale è più recente, il dialogo mette Download cache and rebuild in testa e gli dà il focus, poi propone la cache di questo Mac, se valida, e Rebuild senza cache. Annulla è in fondo. Come per i file del gioco, il download richiesto da Rebuild apre Cloud library e solo il successo nella stessa richiesta riprende la compilazione. Se l'esito cloud richiede un Rebuild completo, Arcane riusa la cache locale verificata con la stessa catena shader dell'app installata; se nessuna cache locale è compatibile, usa i file originali e una cache temporanea. La scelta esplicita senza cache usa sempre una cache temporanea. Dopo l'installazione, un'app diversa dal manifest risulta «Newer on this Mac» e resta da inviare manualmente.

Free up space apre una conferma con le dimensioni e una selezione per app, cache e file del gioco. Il riepilogo indica la dimensione totale da spostare nel Cestino su questo Mac, se nota; i salvataggi restano intatti e la copia verificata resta sul cloud personale. Solo le copie sincronizzate sono selezionabili; app e cache partono selezionate quando disponibili, i file del gioco no. La conferma precede una nuova verifica prima del Cestino. Send, Download e Free rifiutano app e cache sovrapposte ai percorsi di salvataggio effettivi, anche senza slot già creati. La voce di libreria resta e lo spazio ritorna quando si svuota il Cestino. Invio, download e liberazione passano per la stessa coda. Cancel rimuove la richiesta in coda o annulla quella attiva; B chiude solo il pannello.

**Uscire durante una compilazione o un trasferimento.** Cmd+Q, Quit nella barra menu, Power → Quit e la chiusura della finestra principale aprono la stessa conferma nella finestra. Con una compilazione in corso o in preparazione la conferma nomina il gioco, e aggiunge il trasferimento se ce n'è uno; se la compilazione finisce con la conferma aperta, questa si chiude senza uscire. Restart app aspetta la fine della compilazione. Resta ha il focus iniziale: chiude la conferma e lascia proseguire il lavoro. Quit ferma il trasferimento, attende la scrittura della coda e poi chiude l'app. Se un'app è pronta ma non ancora installata, Arcane pulisce il bundle temporaneo senza toccare quello installato. Al prossimo avvio gli invii partiti o in coda vanno confermati di nuovo dalle schede dei giochi; gli altri lavori idonei ripartono in ordine, riusando i file v2 verificabili. Per la liberazione parziale Arcane verifica di nuovo solo ciò che può ancora andare nel Cestino. L'aggiornamento resta bloccato mentre ci sono trasferimenti.

Se al Build o Rebuild mancano file locali ma il cloud li ha, Arcane mostra la dimensione da scaricare. Download accoda il ripristino per lo stesso fornitore, cartella e selezione; se la nuova verifica non corrisponde, non scarica da un’altra fonte. Solo il ripristino riuscito nella stessa sessione riprende il percorso di build, con i normali controlli per cache e toolchain.

Dopo una compilazione interrotta, la pagina del gioco conserva Play per la copia installata. Senza copia giocabile propone di rilanciare o di aprire Setup, e apre il log solo se appartiene al tentativo interrotto. Il ritiro del gioco resta in Options.

**Library refresh.** `AppViewModel.refreshLibrary` → `LibraryRefreshModel.start`: scansione locale, `CatalogSourcesModel.refresh` e `refreshCloudGames` in parallelo → `adoptCloudListingAfterScan` aggiunge il cloud a ciò che la scansione ha pubblicato → `checkCloudCatalog(after:)`. Dopo Cancel, una scansione locale ancora in corso può finire di leggere, ma non pubblica il risultato e non rilancia l'importazione cloud. Se l'attesa di `CatalogSourcesModel.settled()` è annullata, smette subito di osservare senza fermare una scansione avviata separatamente o che ha sostituito la precedente.

In Attività, Stop refresh annulla la richiesta in corso. Un esito parziale conserva le schede e, se nota, la data della lettura completa. View results apre le righe della lettura corrente quando identifica giochi o cartelle: mostra cosa è aggiunto, già presente o da verificare. Una lettura senza righe mantiene l’esito globale. Options → Remove from library su una scheda solo cloud chiede conferma per il solo record: il modello ricontrolla sotto il lease che non ci siano file da spostare. Se l’esito di scrittura è incerto, l’azione ricarica il catalogo.

L'apertura del pannello Cloud legge le revisioni e confronta i contenuti locali; riusa le impronte di app e cache anche dopo un riavvio, se sono ancora valide. Come Resume, l'importazione, Free up space, Download e la migrazione `.aar`, il pannello usa la revisione più recente di ciascuna parte tra la cartella nominata e quella del solo ID. Un percorso ambiguo resta non verificato, non assente. Se il demone rclone è indisponibile, i comandi singoli mantengono la stessa distinzione.

**Errori cloud.** In Cloud library e nel centro attività Retry rimette in coda la stessa operazione con nuove verifiche, tranne gli invii e le richieste senza destinazione salvata o con un eseguibile non più verificabile, da confermare di nuovo nel pannello Cloud library. Se la destinazione di un invio è cambiata, l'avviso mostra quella precedente senza avviare un nuovo invio. Refresh rilegge lo stato. Credenziali scadute o revocate riaprono il passo Account; cartella mancante riapre direttamente il passo Folder, sul percorso della libreria o dei file del gioco. Quota Drive esaurita apre la gestione dello spazio Google. Il Mac senza spazio offre Storage senza avviare il download. Se la coda non si salva, un avviso una tantum spiega che il lavoro continua ma potrebbe non riprendere dopo l'uscita.

Se la connessione cade durante un trasferimento, il lavoro resta in testa. Anche dopo aver chiuso l'avviso, sia il pannello del gioco sia il centro attività mostrano il motivo e Resume per la stessa richiesta. Se era un invio, Resume chiede una nuova conferma invece di trasmettere i file correnti. Un trasferimento in attesa di un gioco aperto riparte quando il gioco si chiude.

Pause ferma un download idoneo di app o file di gioco dal pannello Cloud o da Attività. La testa resta ferma anche dopo un riavvio. Resume ricontrolla la stessa richiesta prima di avviarla; Cancel resta distinto da Pause e vale anche se si esce subito dopo.

Prima di togliere dalla coda un invio da riconfermare, Arcane salva il risultato con lo stesso identificatore e sincronizza file e directory. Se non ci riesce, la richiesta resta nella coda su disco. Un arresto tra le due scritture non duplica il risultato al riavvio.

**File del gioco (Porting).** Data la selezione del gioco, `CloudGameSources` riusa i file remoti con MD5 uguale e invia solo gli assenti; una divergenza blocca un nuovo invio. Il download conta i file mancanti con copia remota verificabile e controlla lo spazio totale prima del primo file. Per le sorgenti importate crea una cartella dedicata nel profilo, solo su richiesta di ripristino. Il ripristino pubblica ogni file verificato nella sua cartella; la liberazione sposta nel Cestino solo i file locali appena verificati. Un annullamento non annulla i file già pubblicati o spostati nel Cestino.

**Annullare.** Togliere dai preferiti, nascondere, togliere una tessera Mac, rimettere i valori predefiniti di un gioco, copiarne le impostazioni e cancellare le ricerche agiscono subito: `UndoOffers` mostra un avviso con Undo, ⌘Z fa lo stesso fuori da un campo di testo e il centro attività conserva l’ultimo gesto. L’avviso resta 15 secondi e non prende il focus: X tenuto (solo mentre c’è un avviso) o Tab lo sceglie, ←/→ spostano, A preme, B restituisce la schermata com’era. Resta finché è scelto, sotto il puntatore o con VoiceOver. Tab non si intercetta nei campi di testo né con l’accesso completo da tastiera. Rimuovere una mod o dei trucchi chiede ancora conferma perché sposta file nel Cestino.

**Retirer un gioco.** Dopo la conferma (Game options o la pillola Delete di un porting fallito), `AppViewModel.removeGame` non rimuove subito: il gioco aspetta il tempo di Settings → Library → Games → Time to undo a removal (`removeUndoDelay`, 10 s; Aucun, 5, 20, 30 s, 1 min). Intanto la sua tessera resta al suo posto in mezza tinta, Play non parte, e l’avviso Undo mostra i secondi rimasti e una barra che si svuota (senza barra con Riduci movimento). Il conto si ferma mentre l’avviso è scelto, sotto il puntatore o letto da VoiceOver (il testo o il pulsante), e l’avviso lo dice; si ferma anche mentre una schermata lo copre (menu, Settings, Game options), perché lì il giocatore non vede il tempo che resta. VoiceOver lo annuncia una volta con il tempo. Undo, ⌘Z o il centro attività lo annullano; a zero `deletePortedGame` toglie il gioco e manda i suoi file nel Cestino. Un secondo ritiro, un altro profilo o l’uscita dall’app (`applicationWillTerminate`) concludono subito il ritiro; un arresto brusco lo lascia nella libreria. Un altro gesto con Undo (preferiti, valori predefiniti) non lo conclude: il suo avviso aspetta che il ritiro finisca, e il ritiro resta definitivo a zero. Aucun rimuove subito senza avviso. Delete game files mantiene la sua conferma senza attesa. *Perché:* annullare dopo un gesto confermato, come l’invio ritardato di Mail, senza mettere niente nel Cestino finché il gesto non è definitivo.

**Copiare le impostazioni di un gioco.** Options → All settings → General → Copy settings to another game: scelta del gioco, anteprima scorrevole riga per riga, Copy, poi Undo. La lettura del piano non avvia la migrazione delle scelte. Un piano cambiato richiede una nuova conferma. `GameSettingsCopy` lascia env.txt, la rete e ciò che l’altra build non offre; Undo ripristina solo le scelte copiate che non sono state cambiate di nuovo.

**Settings → Cloud library.** Dal pannello Cloud library, Open settings apre la sezione se la libreria è spenta o non configurata. Stato mostra l'ultimo controllo reale, data e azione in caso di errore; Configure cloud library apre l'assistente. L'interruttore entra nella bozza e si applica, dopo Save, solo alla connessione di partenza. Unfollow chiede conferma prima di togliere le schede presenti solo nel riferimento. Seguire un riferimento, cambiare cartella o scegliere un altro eseguibile conserva il proprio percorso, per non separare la verifica dall'autorizzazione. Reset group ripristina solo pulsante Cloud, link e badge. Test connection verifica gli ID approvati e l'accesso, senza importare; Retry ripete il controllo anche se manca ancora l'archivio. Disconnect dice cosa cancella: **Disconnect and keep the ID and secret** (focus iniziale) svuota solo il token (`rclone config update … token=`) e verifica il risultato con `rclone config redacted`, quindi l'ID e il segreto Google restano nel file cifrato di rclone senza passare da Oort NX; **Erase everything** elimina il remote. Ricollegarsi usa l'ID e il segreto conservati; **Google ID and secret** in Advanced li cancella dopo conferma.

Se manca rclone, Configure o Turn on presenta origine, dimensione, licenza e scopo, con il focus su Cancel. rclone legge e scrive nel Drive del giocatore, senza inviare nulla a Oort NX. Dopo Download, Stato mostra un solo avanzamento, Cancel e, in caso di errore, Retry. Una libreria che usava la copia integrata mostra una sola proposta all'avvio, poi Continue in Stato; la stessa conferma mostra l'eventuale percorso esplicito dei file del gioco salvato in 0.3.0 e lo lega a un ID solo dopo verifica. Prima del consenso, Arcane non riprende i trasferimenti e rifiuta una copia alternativa che usa una configurazione separata. Turn off conserva configurazione e file e offre il Cestino per la sola copia gestita non scelta separatamente. Disconnect offre lo stesso ritiro dopo aver rimosso il remote locale. Advanced lo rende disponibile a libreria spenta.

Il download di rclone rifiuta una dimensione dichiarata diversa da quella prevista e annulla la ricezione se arrivano più byte del previsto. Verifica lo SHA‑256 dello ZIP temporaneo prima di estrarre il binario; verifica firma e hash del binario prima di installarlo. Annullamento o errore lasciano intatta qualsiasi copia già installata.

**Settings → Switch → Engine e Settings → Multiplayer.** Newest engine, Update e Back to tested chiedono conferma prima di modificare il checkout; il pin del bundle è di sola lettura. L'override manuale della toolchain, il VPN, il default multigiocatore, la modalità locale, l'adattatore e l'ID client pubblico entrano nella bozza comune. Cambiare VPN imposta l'adattatore su Automatic nella bozza. L'editor dell’ID restituisce il valore a Settings senza usarlo per l'accesso prima del salvataggio.

**Settings → Permissions.** Ogni stato ha un nome e un’icona. Ask for everything missing passa alla richiesta successiva solo dopo una risposta, anche se è un rifiuto. Se la lettura di una cartella non risponde entro 10 s, la riga lo indica e la serie si ferma. Se macOS non ha ancora chiuso la richiesta, Oort NX non ne apre un'altra, neanche riaprendo la pagina. Poi un'altra pressione può riprovare. La riga Google Drive verifica il portachiavi con Check, senza verificare Drive.

**Tornare dal browser o dal Finder.** Apri la pagina o la cartella da Oort NX con il controller. Nell’app che si apre, tieni Menu per un secondo per tornare alla schermata di partenza. Una pressione breve, un cambio d’app o un controller scollegato non fanno tornare Oort NX. Dopo un accesso riuscito a Google o Nextendo, Oort NX chiede di tornare davanti se il browser aperto per l’accesso è ancora in primo piano e il collegamento è partito dal controller.

**Game Options → All settings.** La pagina completa resta separata dalle azioni rapide. I controlli disponibili sono raggruppati per argomento; le chiavi sconosciute e le righe non modificabili di `env.txt` sono in Other. Mods, Cheats e Saves si aprono nel dettaglio, con le stesse conferme. B/Esc torna alla barra, poi al pannello rapido sulla riga All settings. Le modifiche per il gioco si applicano come prima, senza toccare la bozza di Settings.

**Settings → Controllers o Game Options → Players.** Una scheda per manetta collegata: numero, ritratto e nome del suo giocatore, modello e batteria. Accenderne una aggiunge un giocatore, spegnerla toglie la scheda. Una manetta che il suo giocatore ha lasciato per un'altra è «Nessuno», senza numero. La tastiera ha una scheda quando è il giocatore 1 da sola o quando non c'è nessuna manetta.

Quando non c'è più posto, la frase sotto il titolo di Giocatori non invita ad accendere un'altra manetta: «8 controller · massimo» con otto manette, «8 giocatori» con sette manette e la tastiera come giocatore a sé.

**Cambia giocatore.** A su una scheda, in Giocatori o in Settings → Controllers, apre «Chi gioca con questo controller?» per quella manetta. Da Game Options la risposta è salvata subito. Da Settings resta nella bozza fino a Save, anche ciò che il profilo ricorda della manetta, e i codici autorizzano solo il piano confermato. B in Giocatori torna alle impostazioni o alle opzioni senza avviare il gioco. I nomi valgono per Offline e Local, non sostituiscono il nome Nextendo.

Con tutte le manette sul giocatore 1, accenderne un'altra non aggiunge un giocatore. La frase sotto il titolo di Giocatori diventa «Tutti i controller per il giocatore 1».

**Settings → Controllers, «Tutti i controller per il giocatore 1».** Spento all'inizio; acceso per chi aveva scelto la vecchia modalità, qualunque fosse il giocatore scelto. Acceso, tutte le manette giocano per il giocatore 1 e i giocatori con le loro manette restano ricordati. «Cambia giocatore» dice allora chi è il giocatore 1, da qualunque scheda: sotto ogni nome c'è «Giocatore 1», e chi viene scelto scambia il posto con l'ultimo, così spento l'interruttore ognuno ha ancora la sua manetta.

**Settings → Controllers, «Ripristina giocatori».** Dopo una conferma, Oort dimentica chi gioca con quale manetta, anche nei profili (`forgetControllers`), e spegne «Tutti i controller per il giocatore 1». I profili restano. Come le altre scelte della pagina, vale dopo Save.

**Una manetta si collega accanto a un'altra.** Se un solo profilo senza codice la conosce ed è libero, torna a quel giocatore senza domande. Altrimenti si apre «Chi gioca con questo controller?», anche quando il suo giocatore gioca già con un altro o quando non è di nessuno. Durante un gioco, un avvio, un dialogo o Settings la domanda aspetta il ritorno al launcher, e sparisce se la manetta si scollega. Non si apre da sola con una sola manetta, con tutte le manette sul giocatore 1 o se è spenta in Settings → Controllers.

**Chi gioca con questo controller?** Sotto ogni nome c'è il numero che avrà. Chi gioca già tiene il suo, e il controller che usava resta di nessuno; se il giocatore 2 prende quello del giocatore 1, diventa il giocatore 1. Con otto giocatori, un nono controller può solo prendere il posto di uno che gioca già. Sinistra e destra spostano, A sceglie. B, Esc o un clic fuori rimandano alla prossima connessione senza cambiare nulla: chi giocava continua con il controller che ha in mano, anche se quello che si accende è l'ultimo che aveva scelto o se Oort non chiede mai. Quando la manetta del giocatore 1 torna e lui si sceglie, quella dell'amico che era rimasta sola resta all'amico.

Un profilo protetto chiede il codice. Nuovo profilo apre una sola scheda: il nome, con i tasti a schermo, poi Done; il ritratto è estratto a sorte e B torna alla domanda, con conferma se un nome è già scritto. Ospite non salva nulla. La domanda conserva il numero con cui si è aperta, anche se la manetta del giocatore 1 si spegne: il nuovo giocatore non ne prende il posto. Passa al numero libero seguente solo se si collega la manetta a cui il piano riserva quel posto.

«Per non chiederlo più: Impostazioni › Controller.» rimanda a **Chiedi chi gioca**, su «Con più controller» o «Mai». La frase sta solo sotto una domanda che si apre da sola, non dopo «Cambia giocatore»: quella riga non la spegne.

**Chi usa Oort cambia.** Chi ha risposto «io» come giocatore 1 era solo chi usava Oort quel giorno: se Camille apre il suo profilo, il giocatore 1 è lei, con quella manetta e nel gioco. Resta al suo posto se gioca con una manetta sua. Una risposta su un altro giocatore 1 vale per quella manetta: quando è spenta, il suo nome non passa a nessuno e il giocatore 1 è chi usa Oort. I posti scelti nella 0.6.3 seguono la stessa regola: il loro giocatore 1 era chi usava Oort. Oort non sa chi tiene una manetta: la prima accesa è di chi usa Oort, anche se un altro ci giocava. Con una sola manetta il gioco non aspetta mai una pressione.

**Le manette collegate hanno tutte un posto dopo il primo.** Qualcuno è sempre il giocatore 1, nel prossimo gioco, sulle schede e sulle luci. Una sola manetta, come quella del giocatore 2 il giorno dopo, è di chi usa Oort. Più manette salgono di posto con i loro giocatori: se quella di Alex si spegne, Camille è 1 e Sam 2. Un ospite resta un ospite, anche se accende la sua dopo. Restano due casi in cui prende il nome di Alex finché la sua è spenta: una manetta che il Mac non riconosce (senza numero di serie), e un ospite senza risposta al posto di qualcuno che non c'è. Il piano resta com'è: i posti tornano quando c'è un giocatore 1. Con la tastiera come giocatore 1 da sola non cambia nulla.

**Cambia giocatore sulla tastiera che gioca da sola.** La stessa domanda si chiama «Chi gioca con la tastiera?» e ogni nome è il giocatore 1. Chi lascia il suo controller per la tastiera lo lascia di nessuno.

**Settings → Controllers → scheda di una manetta.** Numero e nome sono quelli di Giocatori. A apre «Chi gioca con questo controller?», X identifica la manetta. Se un'altra manetta si scollega, il focus resta sulla stessa scheda; se è la sua, va alla prima della riga. Tasti apre la guida sui tasti di gioco. «La tastiera gioca» a parte aggiunge `DM_KBD_PLAYER=own` al lancio, salvo che le impostazioni del gioco lo fissino già (non il suo `env.txt`); le luci e le schede contano allora le manette dal giocatore 2.

**Prima connessione.** Account mantiene una connessione esistente o apre il percorso per aggiungere un client Google. Nella guida, la pagina scorre per tenere visibile il collegamento o il campo che ha il focus. L’assistente distingue il diritto Google sull’intero Drive dalle cartelle usate da Oort. Folders cerca sotto `Games` e propone due cartelle separate in base al contenuto: app e cache da una parte, ROM dall’altra. Dà precedenza alle cartelle tenute per lo stesso account. Il selettore permette di scegliere anche altrove e spiega un’inversione o una cartella inadatta prima di accettarla. Quando non trova una cartella adatta, propone `Games/Switch/Jeux` (oppure `Games/Switch/Oort-nx` se contiene già le ROM ed è disponibile) e `Games/Switch/ROM`. La creazione richiede conferma.

**It’s ready** verifica l’accesso senza cache. **See my games** attiva la libreria, avvia l’importazione e apre **Collection → Cloud**. Il ritorno è a sinistra e l’azione principale ultima a destra, anche per la navigazione; la conferma di spostamento dà il focus iniziale ad Annulla.

**Cambiare cartella cloud.** Senza spostamento, la conferma cambia solo la preferenza; con lo spostamento, la domanda nomina gli archivi, la destinazione e la dimensione e precisa che i file di gioco restano al loro posto. Prima di confermare, sospendi gli invii dagli altri Mac: Drive non offre un blocco tra le due cartelle. Se l'anteprima o Retry segnala un archivio fuori piano, sposta il file indicato fuori dalla vecchia cartella senza eliminarlo. Cancel ferma il comando attivo, anche durante la verifica finale, senza cancellare il registro. Close chiude l’assistente senza abbandonare il piano. Al prossimo avvio lo stesso eseguibile verifica le due cartelle senza spostare altri file. Se il piano non è interamente completato, i trasferimenti restano in pausa e Retry riprende lo stesso piano in Attività. Se gli ID non coincidono, ripristina account e cartelle originali. Se restano copie o nuovi archivi, conserva entrambe le copie e confrontale prima di riprovare. Non usare la 0.3.0 con un registro pendente: non può riprenderlo.

Lo spostamento riguarda solo i manifest e le copie di app e cache, non le sorgenti. In my cloud mostra Game library e ROM library; ciascuna riga apre direttamente il selettore Drive della cartella. Per cambiare solo la libreria ROM si può anche salvare un percorso valido non ancora esistente, senza crearlo. Il percorso ROM esplicito resta invariato durante lo spostamento della libreria di giochi. Se un `GameFiles` implicito esiste all'origine, lo spostamento conserva quel percorso; altrimenti il default rimane implicito e segue la libreria. Details → Cloud mostra il percorso di ogni cartella determinabile. I giochi con i file locali nella stessa cartella usano sottocartelle distinte sul remote, identificate dal title ID base.

Se apri il selettore ROM mentre si controlla la vecchia cartella dei giochi, il controllo riparte al ritorno, sia con Indietro sia scegliendo una cartella. Continua torna disponibile quando il controllo finisce.

**Importazione dalla libreria cloud.** All'avvio, all'attivazione o con Import games from the cloud, Arcane cerca manifest validi e file riconducibili a un title ID nel nome della cartella o del file, senza scaricare app, cache o sorgenti. La selezione in un manifest può indicare un programma NUP preciso; senza manifest non si indovina il contenuto di un NUP né l'identità di un file dal solo nome del gioco. L'esito manuale conta i giochi aggiunti e nomina, senza title ID, quelli da aggiungere dai file sul Mac. I pacchetti Switch riconosciuti nella stessa cartella restano importabili. Un gioco rimosso esplicitamente resta escluso senza modificare Drive. Nelle viste della libreria e in Details, Download ripristina un'app; per le sole sorgenti la tile è attenuata e Download game files diventa Build, poi Play. Il filtro Cloud di Spotlight e Collection mostra solo le voci senza app o sorgenti complete qui.

**Libreria di riferimento.** Condividi manualmente una cartella dedicata, senza chiavi o salvataggi, in Google Drive come Lettore. I lettori possono scaricare ciò che Drive rende visibile. Su quel Mac, in Cloud library → Advanced → Followed library, incolla il link o l'ID: seguire una cartella non condivide la propria. Lo stato mostra cartella, conteggio e sola lettura, oppure No access e come recuperare l'accesso. Le cartelle personali e il riferimento non possono essere uguali né contenersi: il controllo si ripete quando Arcane scrive, crea o sposta. I nuovi titoli usano le stesse tessere; i record illeggibili sono segnalati e non importati. In Details → Cloud, la riga di aggiornamento indica i byte da scaricare sul totale. Unfollow dimentica il riferimento e toglie solo le voci del catalogo senza copia locale; non elimina file.

**Collection → Cloud.** L’assistente apre direttamente il filtro dopo l’attivazione. Se non ci sono tessere, la vista indica se connettere Drive, attendere la ricerca o verificare la connessione. Mostra «nessun gioco da scaricare» solo dopo le verifiche richieste.

**Details → Cloud → Update from my cloud.** Se l’app installata corrisponde alla ricevuta del trasferimento e il cloud personale offre una copia successiva verificabile, la riga mostra la dimensione. La conferma indica quale app sarà sostituita; Arcane ricontrolla entrambe le copie, aspetta la chiusura del gioco e conserva l’app precedente. Una divergenza senza prova non propone lo scambio.

Conclusa l'importazione automatica e ripristinata la coda, Arcane verifica la presenza remota per ogni titolo valido del catalogo in sequenza; il badge solo cloud non richiede di aprire Details. Un errore interrompe il controllo e mostra l'azione di recupero. Le tessere mantengono l'ultima presenza nota anche dopo il riavvio, non uno stato di sincronizzazione. Se arriva un trasferimento, gli lascia la precedenza; spegnere la libreria ferma il controllo.

## 6. Importare o ripristinare un salvataggio

Il primo profilo mantiene i file originali. Gli altri hanno salvataggi e backup distinti; nel
pannello Saves, **Copy saves from another profile** copia il gioco corrente solo in uno spazio vuoto.
**Back up now** usa il salvataggio e la cartella di backup del profilo attivo al momento del comando, anche se il profilo cambia mentre il lavoro attende in coda.
Un recupero fallito blocca soltanto il percorso del profilo interessato; un'operazione ancora attiva resta esclusiva per l'intero gioco.
Un errore di lettura dei profili rifiuta la gestione dei salvataggi e il recupero automatico invece di scegliere il profilo originale.
Un rollback ripete una copia parziale a partire dal backup verificato prima di riabilitare Play.
Se la scelta cloud della libreria blocca **Import save**, **Settings** chiude il pannello e apre **Settings → Saves**.

```mermaid
flowchart TD
    A["SavesPanel"] --> B["SavePanelModel"]
    B --> C["AppViewModel+Saves: SaveLocation, identità, cloud"]
    C -->|"cloud attivo o gioco aperto"| X["Rifiuto con motivo (SaveFailure)"]
    C --> D["SaveOperationGate: lease"]
    D --> E["SaveSnapshotStore.stageImport / SaveRestorePreview<br/>copia accanto, hash, anteprima From → To"]
    E --> F["Conferma: sorgente, staging e salvataggio attuale<br/>schema 1: due slot · schema 2: tutti gli utenti + registro"]
    F --> G["SaveTransaction: backup completo → journal → soli pezzi da modificare<br/>verifica originali; registro per ultimo"]
    G --> H["SeleneSuccessNotice"]
    G -.->|"interruzione"| I["Al prossimo avvio: rollback o verifica dal journal<br/>Play attende"]
```

## 7. Installare una mod

```mermaid
flowchart TD
    A["Fascia Mods o card Mods (store)"] --> B["GameBananaMatch: pagina del gioco"]
    B --> C["AvailableModsFinder + ModSupport<br/>RomFS, patch ExeFS o entrambi affiancati"]
    B --> S["Fascia: Search mods, nome o link"]
    S --> C
    B --> M["Fascia: Show more, +12 mod nei limiti;<br/>su/giù e rotella raggiungono le nuove righe"]
    M --> C
    C --> D["ModDetailPanel: Install"]
    D --> E["ModDownload (host GameBanana) · dimensione e MD5"]
    E --> F["ModInstaller: bsdtar, niente .. / link"]
    F --> G["ModStore.adopt: ordine e stato in mods/TID.json"]
    L["Game options → Mods → Import code mod<br/>in fondo a Code mods, visibile anche senza mod;<br/>copia exefs senza spostare l'originale"] --> G
    G -->|"RomFS"| H["EnvFileEditor scrive DM_ROMFS_OVERLAY in env.txt"]
    G --> C2["ModsPanel: controlla DMCommit e profilo Z-A in background<br/>esclude solo arc/data.trpfd se la fusione è attiva"]
    H --> I["L'engine legge le mod al prossimo avvio del gioco"]
    G -->|"ExeFS"| C3{"Selezione vuota o uguale al gruppo nel bundle?"}
    C3 -->|"sì"| I
    C3 -->|"no"| R["Mostra Rebuild"]
    G -->|"Play together = Online"| NX["Code mods off; la riga Turn off for online play disattiva RomFS dati o incerto"]
    R --> P["BuildService: patch accese in ordine → --mods"]
```

## 8. Cambiare un'impostazione

**Motore:** la lettura locale distingue il pin, il checkout e l’obiettivo scelto. Il pulsante Upstream apre una consultazione esplicita; il dialogo si riferisce alla stessa revisione del riepilogo. Aprire Chiavi mostra stato e numero di generazioni senza mostrare il percorso privato o modificare i permessi.

**Settings → Sound.** Il giocatore sceglie il pacchetto e l’evento da ascoltare. Sound pack scorre Oort, Frost, Mist, Nucleus e Other; con Other compare la riga Other pack con Selene, Pollen, Umbra, Impulsion e i pacchetti importati. Tornando su Other mentre la pagina resta aperta si ritrova l’ultimo pacchetto scelto lì (Selene dopo la riapertura). Import sound pack legge una cartella o un archivio `.oortsound` e mostra nome, autore, licenza, versione ed eventi. Solo Import conferma la copia, senza attivarla. Remove sposta nel Cestino solo la copia importata; se era attiva, torna Selene. Un pacchetto selezionato illeggibile ripiega su Selene e la sezione spiega il motivo. Reset group mantiene le copie e seleziona Selene.

In Spotlight e Collection, la barra Integrations apre il catalogo, come la rubrica Settings → Integrations. Con tastiera o controller, Su raggiunge il ritratto se presente e Sinistra raggiunge la barra; senza ritratto basta Su. Giù torna ai giochi. Su/Giù sceglie una riga tra Fonti, Motori e Servizi; Apri presenta il dettaglio. Dal dettaglio si raggiungono le impostazioni esistenti senza azionare il controllo; per nxnative si possono aprire i giochi Switch senza avviarli. Il pulsante di nxnative apre la prima cosa da sistemare: senza motore o con le nuove build bloccate, **Open Setup** apre Get ready; poi le chiavi Switch (**Open key settings**, riga `prod.keys` di Settings → Keys) quando la cartella è trovata e le chiavi mancano o sono rifiutate; il selettore di file si apre solo su richiesta del giocatore. Indietro ripristina il dettaglio, la riga e il punto di partenza.

On Windows and Linux, **All integrations** in Settings and the integration entries in Activity open the shared catalog. Select a row for its detail; X or its switch changes the choice when no settings draft is pending. Steam can open its games in the library without launching them. The online-information detail confirms deletion with Cancel focused first. Back from a detail restores its row; Back from the catalog restores the entry that opened it.
La destinazione Switch mostra lo stato già noto. Re-check controlla la compatibilità senza importare chiavi; l'import resta nelle impostazioni delle chiavi e nel Setup.
La destinazione Nextendo mostra lo stato noto senza contattare il servizio. Check status e Sign in sono azioni separate; l'accesso normale dalle impostazioni mantiene il controllo automatico.
Aprire Drive da Integrations non ripropone un recupero pendente e non esegue rclone; aprire Advanced avvia l'ispezione locale.
Aprire Drive da Integrations non ripropone un recupero pendente e non esegue rclone; aprire Folders and connection tools avvia l'ispezione locale. La scelta manuale conserva il percorso del collegamento rclone, non la versione a cui punta; si verifica che la sua destinazione sia un file eseguibile.
In Spotlight, la rotella toglie il focus dalla barra quando porta il focus nella pagina del gioco. X, Y e i salti della riga non passano ai giochi mentre la barra è ancora a fuoco.

La prima tessera di Spotlight filtra per piattaforma senza cambiare schermata. A, Invio o un clic aprono; Su/Giù o le frecce sulla tessera scorrono fra Tutti e le piattaforme presenti. Le copertine seguono dopo una breve pausa, con il filtro e l'ordinamento già scelti. A/B, Invio/Esc o un clic sulla tessera chiudono e lasciano il fuoco sulla tessera. L'apertura di un risultato di ricerca fuori piattaforma mostra tutti i giochi senza cambiare la preferenza del profilo.

```mermaid
flowchart TD
    A["Riga in Settings"] --> B["Bozza: segno e valore precedente"]
    B --> P["Anteprima per aspetto, suono e lingua"]
    B --> C["Save (Y) o uscita: un riepilogo"]
    C -->|"Save"| D["Confronto, sostituzione atomica e lettura di verifica"]
    D -->|"errore o conflitto"| C
    C -->|"Scarta"| E["Ripristina le anteprime"]
    C -->|"Continua"| B
```

Cambiare sezione non chiude la bozza; Back dalla barra, Menu e Quit la chiudono solo dopo una scelta se è cambiata. Salva è a fuoco; Esc o B continua a modificare, anche se Scarta è a fuoco. Il riepilogo occupa l'altezza delle prime cinque voci e scorre quando ce ne sono di più. Il reset delle preferenze in `AppSettings` entra nella bozza. In Porting → Game folders, il reset del gruppo non cambia le cartelle. Il pulsante Reset nella riga Game apps ripristina solo quella cartella.

Anche Restart app dalla ricerca attende questa scelta prima di preparare il riavvio. Continue editing settings non avvia l'aiuto di riapertura; Save e Leave without saving riprendono solo dopo un nuovo controllo dei blocchi.

Nel menu rapido, Theme apre prima i colori con anteprima viva; A applica la palette e passa alla selezione dello sfondo. Oort (`oort`) è il default senza preferenza; Arcane (`selene`) conserva il blu classico; le alternative Arcane Crystal e Arcane Flow salvano `arcane-crystal` e `arcane-flow` nello stesso `colorThemeID`. La shell conserva un backdrop persistente; le pagine ne dichiarano stile, pausa e Mods con `SeleneBackdropRequest`, mantenendo artwork e maschere locali. La shell passa la palette completa in `SeleneBackdropStyle`: cambia il valore dell’ambiente e aggiorna sfondo e maschere anche senza spostare la selezione. La superficie usa lo stesso renderer, con orologio e regole di pausa condivisi. Le particelle sono sempre morbide, senza una scelta aggiuntiva. La scelta dello sfondo mantiene il dialogo di destinazione esistente.

Settings → General → At startup passa da «Chi gioca?» a «Ultimo profilo» e poi ai nomi dei singoli profili. Il vecchio interruttore acceso equivale a «Chi gioca?», spento a «Ultimo profilo». Un profilo fisso rimosso riporta a «Chi gioca?». Un profilo bloccato apre il selettore con il suo ritratto a fuoco, anziché entrare automaticamente. Nel selettore `+` aggiunge, Y apre Identity per il profilo attivo fuori dall’avvio e X apre una conferma con Keep a fuoco, quando l’azione è disponibile. Il selettore di avvio non è annullabile.

La procedura guidata crea un profilo e lo salva dopo nome, avatar, tema e sfondo. B torna al passo precedente; al primo passo esce, come la croce da qualsiasi passo, con conferma solo se la bozza è cambiata. L’anteprima non cambia l’aspetto già salvato. Una nuova immagine di sfondo si copia alla conferma. Identity modifica il profilo attivo: il nome apre solo la tastiera Selene, non i quattro passi.

La rimozione non è disponibile per il profilo originale: conserva l'accesso a preferiti e attività storici.

Il carosello degli avatar usa artwork già nella cache, con ritaglio sul volto rilevato o al centro, e simboli neutri del sistema. L’ultima tessera apre la scelta di una foto, con assi e zoom per inquadrarla; B o Esc annulla. Per le GIF si conservano i fotogrammi e i tempi; con Riduci movimento si vede solo il primo.

Home con la disposizione Arcane, Cambia profilo e un clic su Profili nella barra Spotlight aprono il selettore. La carta Attività di Spotlight, il ritratto a destra e Profilo → Il mio profilo aprono la pagina profilo anche senza conto. I pulsanti Modifica, Nextendo e Verrou aprono le rispettive sezioni Identity, Nextendo e Security di Settings; Menu premuto apre Profile page, per attivare e riordinare le sette schede. B torna al profilo. Le anteprime dei giochi aprono i dettagli; «Vedi tutto» apre Collection nell'ordine proprio della scheda o il dettaglio Amici o Obiettivi, senza toccare le preferenze globali. Il vecchio pannello non è più separato: codice e Nextendo sono in Settings. Un profilo bloccato chiede il PIN o Touch ID, se disponibile; Touch ID riconosce l’utente macOS, non distingue i profili Arcane. Senza codice né Touch ID si può scegliere un altro profilo; non c’è un ripristino dal servizio online.

Il tastierino condiviso accetta croce, stick, frecce, cifre e clic. A/Invio preme il tasto in focus; ⌫ o X cancella l'ultima cifra; B/Esc annulla. ✓, Menu/+ o ⌘Invio confermano dopo quattro cifre. In Settings → Account si può impostare, cambiare o rimuovere il codice: per cambiarlo si inserisce il codice attuale, poi il nuovo due volte. Fino al salvataggio il codice precedente resta valido. Per rimuoverlo si usa il PIN attuale o Touch ID.

Sulla carta Attività, X o un clic sul suggerimento mostra o nasconde «Compilati di recente», e la scelta resta al riavvio. Y apre ancora il menu della carta. Il centro attività per trasferimenti e compilazioni resta distinto.

Passare a un altro profilo con un gioco aperto chiede conferma. Arcane chiude i giochi Switch e aspetta che finiscano; i giochi Steam si chiudono manualmente. L’ospite gioca a Switch offline senza conto né cloud dei salvataggi. Entrare e uscire richiede conferma; i dati salvati rimangono separati sul Mac, senza ripresa dal selettore per il prossimo ospite. I giochi Steam non partono come ospite perché Arcane non può separarne le partite.

Se l’ospite chiede di chiudere l’app, la conferma dell’ospite precede la chiusura delle code e l’eventuale conferma cloud. Annullare lascia l’app operativa.

Quando cambia il profilo, le notifiche di fine sessione e degli obiettivi del profilo precedente non restano visibili né in attesa.

La migrazione salva i file precedenti una sola volta in `profiles-migration-backup`, senza credenziali. Per ripristinarli, con Arcane chiuso, conservare prima una copia dei dati attuali; poi rimettere i file del backup e spostare fuori dalla cartella attiva `profiles.json` e `profiles-active` se non erano presenti nel backup. La copia attuale conserva le sessioni successive alla migrazione.

La barra laterale mostra le rubriche di `SettingsCategory`. A o clic su un argomento aprono la pagina nella stessa colonna; B/Esc risalgono all’argomento, alla barra e poi all’uscita. All e Changed filtrano la ricerca in alto; aprire un risultato mira alla riga, tornare ripristina il risultato e la ricerca. Il salvataggio non dipende dalla pagina aperta.

In Settings → Account → Nextendo, la scheda legge il conto all'apertura, al completamento di Sign in e con Check status, senza polling. Mostra un dettaglio sotto l'errore e apre il conto sul sito quando manca il collegamento Discord o la conferma dell'e-mail. In Amici si può mandare una richiesta con un codice o da Giocatori recenti, accettare o rifiutare una richiesta ricevuta e rimuovere un amico dopo conferma. Le richieste inviate restano in attesa e non hanno azioni. Il risultato compare nel pannello e una scrittura confermata ricarica le liste; se la rilettura fallisce o l'esito è incerto, Check status rilegge senza reinviare. Il codice personale si può copiare e il profilo si può ancora aprire nel browser. Le letture in corso si annullano quando si lascia la pagina; una rotazione già avviata termina per conservare il token condiviso.

Sign in apre il browser predefinito e la riga offre Cancel finché attende la callback loopback. Una callback valida porta allo scambio PKCE e allo store condiviso del motore; Sign out rimuove solo il token locale. Nelle Opzioni, Play ha il focus iniziale; Play together viene subito dopo, per le build che dichiarano le modalità di rete.

La shell controlla la presenza del token del profilo attivo all’apertura, al cambio di profilo e ogni 180 s: solo con un token legge i contatori pubblici. Per l’ospite non avvia la lettura. In Settings → Multiplayer → Nextendo players, spegnere tutti e quattro gli interruttori ferma la lettura anche in anteprima; se sono già tutti spenti nel file, la lettura riprende solo dopo aver salvato un interruttore attivo.

Nel profilo, Mostrati online pubblica la presenza senza titolo; Mostra il gioco in corso è un consenso separato, efficace al prossimo lancio e solo se la presenza è attiva. Un rifiuto del servizio mostra una nota discreta senza cambiare lo stato dell’account. La pagina profilo controlla il conto all’apertura; il pannello di gestione aperto aggiorna le liste ogni 60 s. Aggiorna anticipa la lettura e la riga mostra il tempo dall’ultimo aggiornamento riuscito. Gli amici in gioco mostrano il titolo quando disponibile.

Play together mostra lo stato della VPN scelta e offre Scarica o Apri. Advanced raccoglie la scelta LAN o comunicazione locale e l'adattatore manuale. Reset group torna a Nessuna VPN, Offline, copertine e gioco selezionato attivi e impostazioni avanzate automatiche.

In System → About, **Support Oort NX** apre il profilo Ko-fi di Sofian. Nei crediti, la scheda Arcane attribuisce il progetto a Bium23 e apre il repository originale. Clic, Invio o conferma del controller aprono il browser senza cambiare le impostazioni.

Tornando alla home, le viste delle tessere ricreate leggono subito le immagini decodificate in `TileArtMemo`; i task caricano quelle mancanti e rivalidano i file Steam. La cover della card Mods resta nel `ModStoreHost` posseduto dalla shell ed è rivalidata in background rispetto agli abbinamenti correnti.

La scheda Switch usa la fonte Nintendo Store originale di Arcane quando si seleziona o apre un gioco. Nintendo Europe aggiunge i campi mancanti e il link locale dal prodotto trovato per ID; Nlib e Wikipedia possono completare il testo nella lingua dell'app. Le modifiche da Change metadata restano locali e prevalgono. In Settings → Storage, svuotare la cache dei metadati scarta anche i risultati di precaricamento già letti ma non ancora mostrati. Una nuova apertura può caricare dati aggiornati.

## 9. Aggiornare l'app

```mermaid
flowchart TD
    A["AppUpdater: release più recente su GitHub"] --> M{"Il Mac soddisfa il minimo dichiarato?"}
    A -->|"senza connessione"| O["Offline · Retry o Close"]
    M -->|"no"| N["Requisito in Settings → About<br/>Check now mostra i dettagli con OK"]
    M -->|"sì o minimo non dichiarato"| B{"AppUpdate.mayInstall<br/>versione più nuova e copia installabile"}
    B -->|"no (copia Dev o sola lettura)"| X["Solo note di rilascio"]
    B -->|"sì"| U["Installata → proposta · novità, motore e note"]
    U -->|"attività Cloud in corso"| L["Motivo accanto alle azioni · Update non disponibile"]
    L -->|"il Cloud finisce"| U
    U -->|"premendo Update"| C["AppUpdateDownload: dimensione dichiarata, host GitHub"]
    C --> D["validate_update.py: struttura e percorsi"]
    D --> F["Controllo di versione, identità e firma"]
    F --> E{"Gate e lease di installazione disponibili?"}
    E -->|"no"| W["Pronto · conserva ZIP"]
    W -->|"Install"| D
    E -->|"sì"| G["Copia in cartella esclusiva sul volume corrente"]
    G --> H["Scambio atomico"]
    H --> I["Vecchia app nel Cestino; se fallisce, conservarla nella cartella esclusiva"]
    I --> J["Riavvio allo stesso percorso"]
    J -->|"non si riapre"| K["Update installed · note di release · Quit Oort NX o Later"]
```

Alla chiusura successiva, una copia release che si chiama ancora `NX Library.app` diventa `Oort NX.app` se la destinazione è libera; una copia `Arcane.app` resta al suo percorso (`AppBundleRename`, chiamato da `AppDelegate.applicationWillTerminate`). Non succede se un riavvio è in programma, perché l'aiuto che riapre l'app usa il percorso attuale.

Dopo l'adozione delle preferenze sotto il nuovo identificativo, **See permissions** apre la pagina Permissions e **Later** chiude l'avviso. Entrambe le risposte chiudono l'avviso una volta per tutte. Un clic sullo sfondo lo lascia aperto; se si esce senza rispondere, l'avviso può riapparire al prossimo avvio.

Dopo il riavvio, Setup confronta l'engine locale con il pin della nuova app. Se la release specifica un repository, Clone, Update e Switch usano quello. Install all può clonare in una cartella mancante, ma per cambiare un checkout esistente bisogna scegliere la sua scheda e confermare il percorso e la versione. Un checkout modificato resta intatto. I giochi già compilati non vengono ricompilati dalla procedura.

## 10. Preparare il DMG

`scripts/release` passa il bundle firmato a `build_dmg.sh`, che copia `Oort NX.app` senza risorse Finder e aggiunge il collegamento ad Applicazioni. Senza il ripiego esplicito `--plain-dmg`, aggiunge layout, sfondo e icona al volume, non all'app. Monta il DMG UDZO in sola lettura, verifica firma, plist e contenuto e smonta. Solo dopo questi controlli `scripts/release` conserva `Oort-NX-<version>.dmg`. Lo ZIP usato dall'updater è indipendente dal layout; il workflow carica entrambi come artefatti di CI.

Sul sito, `site.yml` affida la release stabile a `site_release.py`, che lascia intatti i file delle guide. Un avvio manuale con `docs_only=true` passa invece a `site_docs.py`; le schede e i download della release non cambiano.

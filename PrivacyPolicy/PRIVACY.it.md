# Informativa sulla privacy

Questa informativa riguarda MacGlanz, di Ilia Bulychov, sia nel download diretto sia nell’edizione Mac App Store.

## Non raccogliamo nulla

MacGlanz **non ha analisi, telemetria, account né pubblicità** e **non effettua connessioni di rete**. Nulla su di te o sui tuoi file viene inviato a noi o ad altri. Se in Impostazioni di Sistema di macOS hai attivato la condivisione con gli sviluppatori, Apple può fornire allo sviluppatore i rapporti sugli arresti anomali; li raccoglie Apple, non l’app.

## Cosa resta sul tuo Mac e per quanto tempo

| Cosa | File o cartella | Per quanto |
|---|---|---|
| Cronologia delle pulizie: percorsi, dimensioni e posizione nel Cestino, per annullare | `history.json` | 90 giorni; le pulizie più vecchie vengono rimosse alla pulizia successiva |
| Registro attività: scansioni, pulizie, annullamenti, modifiche alle impostazioni e altre azioni, con i percorsi dei file quando serve | `audit.jsonl` | 90 giorni; le voci più vecchie vengono rimosse all’avvio dell’app |
| Istantanee del disco dopo una scansione intelligente per la schermata «Modifiche»: percorsi e dimensioni di al massimo 100.000 file più grandi | `snapshots/` | Le due più recenti, l’ultima di ogni giorno per 30 giorni, poi una a settimana per 12 settimane |
| Esclusioni: i percorsi che hai escluso | `ignore.json` | Finché non li rimuovi nelle impostazioni |
| Impostazioni, come lingua e pianificazione | preferenze | Finché non le elimini |

## Edizione Mac App Store

Tutto quanto sopra è nel contenitore dell’app: `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, le impostazioni in `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

L’app legge solo il proprio contenitore e le cartelle che scegli. Per ogni cartella scelta conserva il nome e un segnalibro con ambito di sicurezza (`folder-grants.json`), così la scelta resta dopo il riavvio. Rimuovi una cartella in Impostazioni → Cartelle e il segnalibro viene eliminato.

Per eliminare tutto: chiudi l’app, spostala nel Cestino ed elimina `~/Library/Containers/dev.aistra.macglanz.mas/` (nel Finder: Vai → Vai alla cartella).

## Download diretto

I file sopra sono in `~/Library/Application Support/dev.aistra.macglanz/`, le impostazioni in `~/Library/Preferences/dev.aistra.macglanz.plist`.

| Cosa | File o cartella | Per quanto |
|---|---|---|
| Rapporti di scansione salvati da `macglanz-cli` e `macglanz-mcp` | `reports/` | 90 giorni; i più vecchi vengono rimossi quando se ne salva uno nuovo |
| Richieste degli assistenti IA, le tue risposte e le regole consentite | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | Una richiesta finché non riceve risposta o viene sostituita; le ultime 100 risposte; le regole finché non le revochi |

L’accesso completo al disco è facoltativo. Permette all’app di leggere cache e registri; puoi disattivarlo in Impostazioni di Sistema → Privacy e sicurezza → Accesso completo al disco. MacGlanz legge anche i dati dei browser e l’elenco dei permessi delle app sul tuo Mac per mostrarli; tutto resta sul Mac.

### Per eliminare tutto

1. Disattiva nelle impostazioni l’avvio dell’agente nella barra dei menu all’accesso. Se hai creato una pianificazione con lo strumento da riga di comando, esegui `macglanz-cli schedule remove`.
2. Chiudi MacGlanz e spostalo nel Cestino.
3. Elimina la cartella `~/Library/Application Support/dev.aistra.macglanz/` e il file `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Rimuovi MacGlanz dall’accesso completo al disco in Impostazioni di Sistema.

## Fuori dall’app

I file spostati nel Cestino restano lì finché non viene svuotato. I rapporti esportati restano dove li hai salvati. I link a questa informativa, a GitHub e, solo nel download diretto, a Buy Me a Coffee si aprono nel browser quando fai clic; quei siti hanno le proprie informative.

Domande: support@macglanz.com — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov

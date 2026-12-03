# tearoom-ios-kit

Session: WP-9a StoreKit-Paket für Weatherfold · 3. Dezember 2026

## WP-9a: Das Swift-Paket für den einmaligen Pro-Kauf

Kurz: Das neue Repo `~/Work/Projects/apps/tearoom-ios-kit` enthält ein Swift-Paket mit der Bibliothek `TearoomUnlock`. Sie übernimmt Dahlias Prüf- und Abgleichsregeln für den Pro-Kauf samt Kaufablauf, die Produkt-ID kommt von der App, Speicherung, App Group, Texte und Widget-Regeln bleiben in der App. Getestet mit StoreKitTest im Simulator, Tag `v0.1.0`, kein Remote. Dahlia und Weatherfold sind unverändert.

### Was gebaut ist

1. **Repo und Paket.** Ein Swift-Paket im Wurzelordner (`Package.swift`, Paketname `tearoom-ios-kit`, Bibliothek `TearoomUnlock`), iOS 26, keine fremden Pakete. macOS 26 steht nur drin, damit `swift test` die reinen Regeln auf dem Mac prüft. Dazu README, AGENTS.md, CLAUDE.md, CHANGELOG, `docs/APPROVALS.md`, vier ADRs, `scripts/check` (im Git-Hook) und `scripts/check-full`.

2. **Die API, benannt wie im Android-Kit** (`:unlock`): `OneTimeUnlock(productID:lastVerified:)` mit `start()`, `refresh()`, `buy(using:)`, `restore()`, `clearMessage()`, `stop()`; `state` (beobachtbar) und `states()` (ein `AsyncStream` zum Spiegeln); `UnlockState` (`purchased`, `price`, `priceProblem`, `pending`, `busy`, `message`, `canBuy`); `UnlockMessage` und `PriceProblem` als Codes ohne Text; die reinen Regeln in `UnlockPolicy` mit `UnlockTransaction`.

3. **Die Regeln aus dem Auftrag**, alle aus Dahlias `ProStore` und `ProPolicy` übernommen:

   - Nur geprüfte Transaktionen dieses Produkts schalten frei; andere Produkte werden weder beachtet noch abgeschlossen.

   - `start()` hört zuerst auf `Transaction.updates`, schließt Unerledigtes ab, liest dann den Anspruch und lädt den Preis.

   - Bei jeder Rückkehr in den Vordergrund prüft das Paket selbst neu (`willEnterForeground`), damit keine App das vergisst.

   - Wiederherstellen ausdrücklich über `AppStore.sync()`; ein Abgleich, der durchging und nichts fand, entfernt Pro, einer, der scheiterte, ändert nichts.

   - „Ask to Buy“ gilt als ausstehend, bis die Freigabe kommt.

   - Erstattung oder zurückgenommene Familienfreigabe entfernt Pro, außer ein anderer gültiger Anspruch bleibt.

   - Offline bleibt der zuletzt geprüfte Stand; eine Prüfung, die vor einer Freischaltung begann, kann diese nicht zurücknehmen.

4. **Speicherung bleibt in der App.** Die App gibt ihren gespeicherten Wert als `lastVerified` hinein und schreibt `state.purchased` aus dem Stream in ihre Datei, ihr App-Group-Merkmal und lädt danach die Widgets neu. Das Beispiel steht im README.

5. **Einbindung in Weatherfold.** Über XcodeGen als lokaler Pfad (`path: ../../tearoom-ios-kit` aus `weatherfold/ios`), Produkt `TearoomUnlock`. Ein Tag greift erst mit einem Remote (`url:` plus `from: 0.1.0`), siehe F1.

6. **Hinweis für Dahlias Umstieg** steht im README unter „Switching Dahlia“: Paket einbinden, `ProStore` um `OneTimeUnlock` legen, Stream in `ProCache` und App-Group-Merkmal spiegeln, Codes abbilden, `resumed()` und `ProPolicy.swift` streichen, Screenshot-Hilfen bleiben in Dahlia, `DahliaStoreTests` schrumpfen aufs Spiegeln.

### Tests

38 Tests, alle grün: dreimal hintereinander und einmal über `scripts/check-full`, im Simulator iPhone 17e (iOS 27.2), Xcode 27.2. Je Lauf unter 5 Sekunden.

- **13 Regeltests** (`UnlockPolicyTests`, aus Dahlia übernommen und um Fälle erweitert: Erstattung eines anderen Produkts, veralteter Familienanspruch, geteilter Kauf bei bestätigtem Abgleich). Laufen auch auf dem Mac mit `swift test` (`scripts/check`, im Git-Hook).

- **20 Ablauftests** (`OneTimeUnlockTests`, StoreKitTest mit `Unlock.storekit`, 1,99 €, Deutschland, Familienfreigabe an): Preis in Euro, Erstkauf (abgeschlossen, Meldung), Stream spiegelt den Kauf, Neuinstallation holt den Kauf aus dem Anspruch, gespeicherter Stand gilt vor StoreKits Antwort, Wiederherstellen mit und ohne Kauf, Kauf von einem anderen Gerät über die Updates, anderes Produkt schaltet nicht frei, Abbruch, Ask to Buy freigegeben und abgelehnt, ungültige Signatur, Erstattung während die App läuft und beim nächsten Start, Rückkehr in den Vordergrund prüft neu (ohne Update-Listener), offline mit und ohne Kauf, der Wettlauf zwischen Prüfung und Freischaltung, doppelter Start.

- **5 Familientests** (`FamilySharingTests`): geteilter Kauf schaltet frei, kommt nach Neuinstallation aus dem Anspruch und übersteht einen bestätigten Abgleich, Rücknahme entfernt Pro während die App läuft, Rücknahme bei geschlossener App wirkt beim nächsten Start, eigener (echter StoreKitTest-)Kauf übersteht den Verlust der Familienfreigabe, auch beim nächsten Start.

- Die Ablauf- und Familientests laufen nur in einer leeren Host-App (`TestHost/`), weil StoreKitTest ohne App hängt: Ausprobiert mit `swift test` auf dem Mac und mit dem Paket-Schema im Simulator, beide blieben bei der ersten Sitzung stehen. Die Dateien liegen im selben Testordner, kompilieren aber nur dort, wo `SWIFT_PACKAGE` nicht gesetzt ist.

- Ein früher Lauf hing an einem Stream-Test ohne eigene Frist. Der Test wartet jetzt über die Beobachtung mit Frist, und `scripts/check-full` setzt je Test 60 Sekunden als Obergrenze.

- **Auflösbar aus einem frischen Klon:** Klon des Repos im Scratchpad, dann (a) ein SwiftPM-Paket mit `.package(url: "file://…", from: "0.1.0")`: löst auf `0.1.0` auf und baut; (b) eine XcodeGen-App wie Weatherfold mit `path: ../../tearoom-ios-kit` und `@Environment(\.purchase)` in einer SwiftUI-Ansicht: baut für den iOS-Simulator. Danach gelöscht.

Simulator: Die beiden zuvor laufenden Simulatoren hatten andere Sitzungen heruntergefahren, das noch laufende iPhone 18 Pro Max war von einer anderen Sitzung belegt. Ich habe das iPhone 17e (schon früher benutzt, nicht frisch) mit offenem DeviceHub gestartet und am Ende wieder heruntergefahren. DeviceHub blieb offen, weil der Simulator der anderen Sitzung noch lief.

### Selbst entschieden

- Name `TearoomUnlock` und die Typnamen wie im Android-Kit (`OneTimeUnlock`, `UnlockPolicy`, `UnlockState`), ADR-0002.

- Das Paket enthält nicht nur die reinen Regeln, sondern auch den Ablauf um StoreKit (Zuhören, Abschließen, Wiederherstellen, Kaufen, Preis). Die Fehler und Review-Funde in Dahlia lagen genau dort; nur die Regeln zu teilen hätte den heiklen Teil doppelt gelassen. ADR-0002.

- Die Vordergrund-Prüfung läuft im Paket selbst über `willEnterForeground`, nicht über einen Aufruf der App. `didBecomeActive` hätte nach jedem geschlossenen Systemblatt geprüft.

- Das Kaufblatt wird hineingereicht (`buy(using:)`): Standard `Product.purchase()`, in SwiftUI `@Environment(\.purchase)`. So bleibt das Paket frei von SwiftUI.

- Der Debug-Schalter „zählt als Pro“ bleibt in der App; das Paket kennt nur geprüfte Käufe.

- „Ausstehend“ bleibt wie in Dahlia bestehen, bis eine Freischaltung kommt oder die App neu startet; StoreKit meldet eine abgelehnte Ask-to-Buy-Anfrage nicht.

- Familienfreigabe in den Tests über eine interne Naht (`EntitlementReading`) auf der echten StoreKitTest-Sitzung, weil StoreKitTest keine Familie nachstellen kann (in den Xcode-27.2-Headern geprüft). Der eigene Kauf im Fall „übersteht den Verlust“ ist ein echter StoreKitTest-Kauf. ADR-0003.

- StoreKit-Tests in einer leeren Host-App (`TestHost/`, XcodeGen, `.xcodeproj` nicht eingecheckt), weil `swift test` und das Paket-Schema bei der ersten StoreKitTest-Sitzung hängen. ADR-0004.

- Tags mit `v` vorn (`v0.1.0`), wie im Auftrag; SwiftPM erkennt sie als Version. Den Tag habe ich nach einem reinen Doku-Commit (SwiftUI-Hinweis im README, Testergebnisse hier) einmal versetzt; er war nirgends veröffentlicht.

- ADR-0002 bis 0004 stehen auf „Proposed“; ADR-0001 ist für Repo und Zweck „Accepted“ (F7 a), für die Details „Proposed“. Nach der globalen Regel sind das offene Punkte vor dem ersten Release.

### Offene Fragen

F1. **Wo liegt das Repo?** (a) Öffentlich auf GitHub wie `tearoom-android-kit`, Apache-2.0; Weatherfold und das öffentliche Dahlia-Repo lösen es dann über eine URL und einen Tag auf. (b) Privat; dann bleibt es beim lokalen Pfad, und ein frischer Checkout von Weatherfold oder Dahlia baut die iPhone-App nur mit dem Kit daneben. Empfehlung: (a), weil Dahlias Repo öffentlich ist und der Code keine Geheimnisse enthält. Bis dahin nutzt Weatherfold den lokalen Pfad.

F2. **ADRs annehmen?** ADR-0002 (Ablauf im Paket, Speicherung in der App), ADR-0003 (Familien-Testnaht) und ADR-0004 (wo die Tests laufen) stehen auf „Proposed“. Empfehlung: annehmen, wenn Weatherfold WP-9b ohne Änderung am Paket durchläuft.

F3. **`TearoomLooks` später hierher?** Das Android-Kit hat schon ein Swift-Paket (`apple/TearoomLooks`, dessen ADR-0012). Empfehlung: vorerst dort lassen und erst entscheiden, wenn eine zweite iPhone-App es braucht.

### Was ein Agent nicht prüfen konnte

- Eine echte Familienfreigabe und ihren Widerruf auf Apples Servern, und den Kauf auf einem vom Store signierten Build. Das bleibt bei Weatherfold (Sandbox, dann TestFlight), wie IOS-1 Abschnitt 6 es vorsieht.

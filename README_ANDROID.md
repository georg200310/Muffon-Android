# Muffon 2.5.0 – Android-Portierung

Diese Version basiert auf dem **hochgeladenen Originalquellcode Muffon 2.5.0**. Die Vue-3-Oberfläche, die Seiten, Komponenten, Styles, Musik-API-Aufrufe und der Player-Code bleiben Bestandteil des Projekts.

## Wichtig: keine Website-Verknüpfung

Die App lädt nicht `muffon.app` oder `muffon.netlify.app` in einem Browserfenster. Vite baut die lokale Vue-Anwendung in den Ordner `build/`; Capacitor bündelt genau diese Dateien in der Android-App. Android verwendet für die Darstellung intern eine lokale WebView-Laufzeit, aber die App-Oberfläche und der Anwendungscode werden aus diesem Projekt eingebaut.

Das ist die praktikable Portierung für einen Quellcode, dessen Oberfläche in Vue geschrieben ist. Eine vollständig native Kotlin-/Jetpack-Compose-Neuentwicklung wäre ein separates größeres Projekt.

## Was angepasst wurde

- Electron wird nicht mehr als Android-Build-Abhängigkeit installiert.
- `window.mainProcess` wurde für Android durch eine Capacitor-Kompatibilitätsschicht ersetzt.
- Geräteeinstellungen werden mit Capacitor Preferences gespeichert.
- Externe HTTP(S)-Links werden über Capacitor Browser geöffnet.
- Android-Zurück-Taste und App-URL-Events werden über Capacitor App behandelt.
- Die lokale Audio-Speicherung nutzt Capacitor Filesystem und AES-CBC-Verschlüsselung (abhängig davon, ob die jeweilige Audioquelle den Download aus der App erlaubt).
- Der Vite-Inject-Plugin-Filter überspringt CSS-Dateien, damit Semantic-UI-CSS nicht mehr als JavaScript geparst wird.
- Electron-only-Funktionen (Tray, Discord Rich Presence und Electron-Fensterverwaltung) sind auf Android deaktiviert.

## Voraussetzungen unter Windows

1. Node.js 22 oder neuer.
2. Android Studio 2025.2.1 oder neuer.
3. Im Android Studio SDK Manager Android 16 (API 36) sowie Android SDK Build-Tools und Android SDK Platform-Tools installieren.
4. Internetverbindung für den ersten Paket- und Gradle-Download.

Capacitor 8 verlangt Node.js 22+ und Android Studio 2025.2.1+. Android Studio installiert das passende JDK mit.

## APK bauen

1. ZIP entpacken.
2. `build-android.bat` doppelklicken.
3. Beim ersten Start lädt pnpm die Android-Abhängigkeiten und erzeugt den nativen `android/`-Ordner.
4. Danach werden die Vue-Dateien gebaut, mit Android synchronisiert und die Debug-APK kompiliert.
5. Die APK liegt hier:

   `release/Muffon-2.5.0-debug.apk`

Die erste Ausführung dauert länger, weil Gradle und das Android SDK benötigte Komponenten laden können.

## Android Studio separat öffnen

Nach dem ersten Setup kann `open-android-studio.bat` gestartet werden. Alternativ:

```cmd
corepack pnpm android:open
```

## Muffon-API-Zugang

Die Capacitor-Konfiguration liegt bewusst als `capacitor.config.json` vor. Dadurch ist kein TypeScript-Paket nur zum Einlesen der Capacitor-Konfiguration erforderlich. Falls du zuvor einen Build-Fehler „Could not find installation of TypeScript“ erhalten hast, verwende diese aktualisierte Projektversion und entferne eine alte `capacitor.config.ts`, falls sie in deinem Projektordner noch liegt.

Die Originalanwendung liest `VITE_APP_GUEST_TOKEN` und `VITE_APP_SHARE_ENCRYPTION_KEY` aus `.env`. Eine `.env.example` liegt bei; `build-android.bat` legt beim ersten Start daraus `.env` an. Ein leerer Token verhindert nicht den APK-Build, aber die Muffon-API kann Anfragen ohne gültigen Gast-Token ablehnen. Verwende nur einen Token, den du selbst rechtmäßig nutzen darfst. Keine geheimen Tokens in ein öffentliches Repository hochladen.

## Einschränkungen dieser Android-Portierung

- Die App-Oberfläche ist die originale lokal gebaute Vue-App, nicht eine native Compose-Oberfläche.
- Hintergrund-Audiowiedergabe mit Android-Medienbenachrichtigung und dauerhaftem MediaSession-Service ist noch nicht als nativer Android-Service umgesetzt.
- Discord Rich Presence, System-Tray und mehrere separate Electron-WebContents-Fenster sind Desktop-Funktionen und auf Android deaktiviert.
- Der lokale Dateiimport verwendet aktuell nur begrenzte Metadaten aus dem Dateinamen; der vollständige Electron-Datei-Metadatenpfad ist noch nicht portiert.
- Die App wurde in dieser Umgebung nicht mit Android SDK/Gradle kompiliert und nicht auf einem echten Android-Gerät getestet.

## Lizenz

Muffon ist unter AGPL-3.0 veröffentlicht. Die originale `LICENSE`-Datei wurde beibehalten. Bei Weitergabe einer veränderten Version müssen die Lizenzbedingungen beachtet werden.

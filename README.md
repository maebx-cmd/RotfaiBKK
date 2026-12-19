# Reiseplaner + Rotfai

Branch `reiseplaner`: Rotfai ist hier Teil einer Reiseplaner-App. Neuer Tab **Reisen**:
Reise anlegen (Ziel weltweit, Zeitraum, Tagesfenster, Unterkunft, Hitzegrenze), Wunsch-Sehenswürdigkeiten eintragen
(Öffnungszeiten aus OpenStreetMap), Tage automatisch planen lassen (Gruppierung nach Nähe, Öffnungszeiten,
stündliche gefühlte Temperatur von Open-Meteo, Hitzepausen). In Bangkok rechnet der Plan die Wege mit der
Rotfai-Engine (BTS/MRT/ARL/SRT); jede Etappe öffnet den Rotfai-Planer, eine gewählte Verbindung lässt sich in den
Tagesplan übernehmen. Anderswo: geschätzte Öffi-Zeiten, Route über Apple oder Google Maps.

# Rotfai – Bahn-Navigator für Bangkok

Native iOS-App (Swift/SwiftUI, iOS 17+) im Citymapper-Stil, nur für Bangkoks Schienennetz:
BTS Sukhumvit, Silom und Gold, MRT Blue, Purple, Yellow und Pink, Airport Rail Link, SRT Dark Red (Don Mueang).
Keine Busse – dafür Google Maps oder Apple Maps.

## Funktionen

- **Route planen**: Start = aktueller Standort oder manuell gesucht (Station, Ort, Adresse über Apple Maps). Ziel ebenso.
  Abfahrt jetzt oder zu einer gewählten Zeit (Bangkok-Zeit).
- **Bis zu 4 Bahnverbindungen** (schnellste, günstigste, weniger Umstiege) mit Fußwegen, Umstiegen, Wartezeit nach Takt,
  Fahrpreis je Tarifsystem und Bezahlart (Rabbit Card / Kreditkarte kontaktlos).
- **Vergleich mit Grab Car und Grab Bike**: Fahrzeit von Apple Maps (mit Verkehr, Maut erkannt), Preis als Schätzspanne
  aus den Sätzen in den Einstellungen. Keine Buchung.
- **Routendetail** mit Karte, Zeitleiste, Zwischenhalten, Fahrtrichtung; Übergabe an Apple Karten.
- **Stationen**: planmäßige Abfahrten je Richtung, Umstiege, Betriebszeiten, Orte in der Umgebung.
- **Linien**: Liste, geografischer Netzplan, Tarifübersicht.
- **Gemerkt**: Hotel/Zuhause, Orte, Stationen, Verlauf.

## Daten

| Was | Quelle |
|---|---|
| Stationskoordinaten, Thai-Namen | OpenStreetMap (ODbL), beim Build über Overpass geladen (`tools/build_network.py`) |
| Linienfolge, Umstiege, Takte, Betriebszeiten, Tarife | eigene Zusammenstellung im Skript, Stand Dez. 2026, Näherungswerte |
| Ortssuche, Fußwege, Autofahrzeiten | Apple Maps (MapKit), gratis, ohne API-Schlüssel |

Es gibt keine öffentlichen Echtzeitdaten für BTS/MRT und keine öffentliche Grab-Preis-API.

## Build ohne Mac (GitHub Actions)

`.github/workflows/build.yml` erzeugt die Netzdaten, baut mit XcodeGen unsigniert und legt `Rotfai.ipa` als Release
`build-N` ab (direkt am iPhone ladbar). Protokolle (Datenabgleich, Fehler) landen im Branch `ci-log`.
Installation mit SideStore / LiveContainer.

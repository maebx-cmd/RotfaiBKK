#!/usr/bin/env python3
"""Baut Rotfai/Resources/network.json.

Liniendefinitionen (Reihenfolge, Codes, Tarife, Takte) stehen hier im Skript.
Koordinaten und Thai-Namen kommen aus OpenStreetMap (Overpass, ODbL) und werden
beim GitHub-Actions-Build geladen. Ohne Netz: --offline nutzt das vorhandene
network.json als Koordinatenquelle.

Aufruf:  python3 tools/build_network.py [--offline] [--report report.txt]
"""
import json, math, os, re, sys, time, urllib.request, urllib.parse

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "Rotfai", "Resources", "network.json")
CACHE = os.path.join(ROOT, "tools", "osm_cache.json")

# ---------------------------------------------------------------- Linien
# Jede Station: (Code, englischer Name, [Alternativnamen für den OSM-Abgleich])
def S(code, name, *alt):
    return {"code": code, "name": name, "alt": list(alt)}

LINES = [
    {
        "id": "bts_sukhumvit", "name": "BTS Sukhumvit", "short": "BTS", "system": "bts",
        "color": "7AB648", "textColor": "15171A", "pay": "Rabbit Card oder Ticket",
        "speed": 33, "dwell": 0.6, "hours": ["05:15", "24:00"],
        "headway": {"peak": 3.5, "day": 6, "evening": 7, "night": 9},
        "fare": {"model": "bts"},
        "stations": [
            S("N24", "Khu Khot"), S("N23", "Yaek Kor Por Aor", "Yaek Kor Por Or"),
            S("N22", "Royal Thai Air Force Museum", "Air Force Museum"),
            S("N21", "Bhumibol Adulyadej Hospital"), S("N20", "Saphan Mai"), S("N19", "Sai Yud", "Sai Yut"),
            S("N18", "Phahon Yothin 59"), S("N17", "Wat Phra Sri Mahathat", "Wat Phra Si Mahathat"),
            S("N16", "11th Infantry Regiment"), S("N15", "Bang Bua"), S("N14", "Royal Forest Department"),
            S("N13", "Kasetsart University"), S("N12", "Sena Nikhom"), S("N11", "Ratchayothin"),
            S("N10", "Phahon Yothin 24"), S("N9", "Ha Yaek Lat Phrao", "Ha Yeak Lat Phrao"),
            S("N8", "Mo Chit"), S("N7", "Saphan Khwai", "Saphan Kwai"), S("N5", "Ari"),
            S("N4", "Sanam Pao"), S("N3", "Victory Monument"), S("N2", "Phaya Thai"),
            S("N1", "Ratchathewi"), S("CEN", "Siam"), S("E1", "Chit Lom", "Chidlom"),
            S("E2", "Phloen Chit", "Ploenchit"), S("E3", "Nana"), S("E4", "Asok", "Asoke"),
            S("E5", "Phrom Phong"), S("E6", "Thong Lo", "Thong Lor", "Thonglor"), S("E7", "Ekkamai"),
            S("E8", "Phra Khanong"), S("E9", "On Nut"), S("E10", "Bang Chak"), S("E11", "Punnawithi"),
            S("E12", "Udom Suk"), S("E13", "Bang Na"), S("E14", "Bearing"), S("E15", "Samrong"),
            S("E16", "Pu Chao", "Pu Chao Saming Phrai"), S("E17", "Chang Erawan"),
            S("E18", "Royal Thai Naval Academy"), S("E19", "Pak Nam"), S("E20", "Srinagarindra", "Si Nakharin"),
            S("E21", "Phraek Sa"), S("E22", "Sai Luat"), S("E23", "Kheha", "Kheha Samut Prakan"),
        ],
        "termini": ["Khu Khot", "Kheha"],
    },
    {
        "id": "bts_silom", "name": "BTS Silom", "short": "BTS", "system": "bts",
        "color": "0B7A4B", "textColor": "FFFFFF", "pay": "Rabbit Card oder Ticket",
        "speed": 33, "dwell": 0.6, "hours": ["05:15", "24:00"],
        "headway": {"peak": 4, "day": 6, "evening": 7, "night": 9},
        "fare": {"model": "bts"},
        "stations": [
            S("W1", "National Stadium"), S("CEN", "Siam"), S("S1", "Ratchadamri"), S("S2", "Sala Daeng"),
            S("S3", "Chong Nonsi"), S("S4", "Saint Louis", "St. Louis"), S("S5", "Surasak"),
            S("S6", "Saphan Taksin"), S("S7", "Krung Thon Buri"), S("S8", "Wongwian Yai"),
            S("S9", "Pho Nimit"), S("S10", "Talat Phlu"), S("S11", "Wutthakat"), S("S12", "Bang Wa"),
        ],
        "termini": ["National Stadium", "Bang Wa"],
    },
    {
        "id": "bts_gold", "name": "BTS Gold Line", "short": "Gold", "system": "gold",
        "color": "B8932A", "textColor": "15171A", "pay": "Rabbit Card oder Ticket",
        "speed": 25, "dwell": 0.6, "hours": ["06:00", "24:00"],
        "headway": {"peak": 6, "day": 8, "evening": 8, "night": 10},
        "fare": {"model": "flat", "amount": 17},
        "stations": [S("G1", "Krung Thon Buri"), S("G2", "Charoen Nakhon", "ICONSIAM"), S("G3", "Khlong San")],
        "termini": ["Krung Thon Buri", "Khlong San"],
    },
    {
        "id": "mrt_blue", "name": "MRT Blue Line", "short": "Blue", "system": "mrt_blue",
        "color": "1E4FA3", "textColor": "FFFFFF", "pay": "Kreditkarte kontaktlos oder Token",
        "speed": 35, "dwell": 0.6, "hours": ["05:30", "24:00"],
        "headway": {"peak": 5, "day": 7, "evening": 8, "night": 10},
        "fare": {"model": "table", "table": [17, 20, 22, 25, 27, 29, 32, 34, 37, 39, 42, 44]},
        # Q-förmig: Tha Phra ist Knoten; die Linie wird als Folge von Abschnitten beschrieben
        "stations": [
            S("BL38", "Lak Song"), S("BL37", "Bang Khae"), S("BL36", "Phasi Charoen"), S("BL35", "Phetkasem 48"),
            S("BL34", "Bang Wa"), S("BL33", "Bang Phai"), S("BL01", "Tha Phra"), S("BL02", "Charan 13"),
            S("BL03", "Fai Chai"), S("BL04", "Bang Khun Non"), S("BL05", "Bang Yi Khan"), S("BL06", "Sirindhorn"),
            S("BL07", "Bang Phlat"), S("BL08", "Bang O"), S("BL09", "Bang Pho"), S("BL10", "Tao Poon"),
            S("BL11", "Bang Sue"), S("BL12", "Kamphaeng Phet"), S("BL13", "Chatuchak Park"),
            S("BL14", "Phahon Yothin"), S("BL15", "Lat Phrao"), S("BL16", "Ratchadaphisek"), S("BL17", "Sutthisan"),
            S("BL18", "Huai Khwang"), S("BL19", "Thailand Cultural Centre", "Thailand Cultural Center"),
            S("BL20", "Phra Ram 9", "Rama 9"), S("BL21", "Phetchaburi"), S("BL22", "Sukhumvit"),
            S("BL23", "Queen Sirikit National Convention Centre", "Queen Sirikit National Convention Center", "QSNCC"),
            S("BL24", "Khlong Toei"), S("BL25", "Lumphini"), S("BL26", "Si Lom", "Silom"), S("BL27", "Sam Yan"),
            S("BL28", "Hua Lamphong"), S("BL29", "Wat Mangkon"), S("BL30", "Sam Yot"), S("BL31", "Sanam Chai"),
            S("BL32", "Itsaraphap"),
        ],
        # zusätzliche Kante, die die Schleife schließt
        "extraEdges": [["BL32", "BL01"]],
        "termini": ["Lak Song", "Tha Phra"],
    },
    {
        "id": "mrt_purple", "name": "MRT Purple Line", "short": "Purple", "system": "mrt_purple",
        "color": "6B3FA0", "textColor": "FFFFFF", "pay": "Kreditkarte kontaktlos oder Token",
        "speed": 38, "dwell": 0.6, "hours": ["05:30", "24:00"],
        "headway": {"peak": 6, "day": 10, "evening": 10, "night": 12},
        "fare": {"model": "table", "table": [14, 17, 20, 23, 25, 27, 30, 33, 36, 38, 40, 42]},
        "stations": [
            S("PP01", "Khlong Bang Phai"), S("PP02", "Talad Bang Yai", "Talat Bang Yai"),
            S("PP03", "Sam Yaek Bang Yai"), S("PP04", "Bang Phlu"), S("PP05", "Bang Rak Yai"),
            S("PP06", "Bang Rak Noi Tha It"), S("PP07", "Sai Ma"), S("PP08", "Phra Nang Klao Bridge"),
            S("PP09", "Yaek Nonthaburi 1"), S("PP10", "Bang Krasor", "Bang Kraso"),
            S("PP11", "Nonthaburi Civic Center", "Nonthaburi Civic Centre"), S("PP12", "Ministry of Public Health"),
            S("PP13", "Yaek Tiwanon"), S("PP14", "Wong Sawang"), S("PP15", "Bang Son"), S("PP16", "Tao Poon"),
        ],
        "termini": ["Khlong Bang Phai", "Tao Poon"],
    },
    {
        "id": "mrt_yellow", "name": "MRT Yellow Line", "short": "Yellow", "system": "mrt_yellow",
        "color": "E5B800", "textColor": "15171A", "pay": "Kreditkarte kontaktlos oder Rabbit Card",
        "speed": 33, "dwell": 0.6, "hours": ["06:00", "24:00"],
        "headway": {"peak": 5, "day": 8, "evening": 10, "night": 10},
        "fare": {"model": "linear", "base": 15, "step": 3, "max": 45, "estimate": True},
        "stations": [
            S("YL01", "Lat Phrao"), S("YL02", "Phawana"), S("YL03", "Chok Chai 4"), S("YL04", "Lat Phrao 71"),
            S("YL05", "Lat Phrao 83"), S("YL06", "Mahat Thai"), S("YL07", "Lat Phrao 101"), S("YL08", "Bang Kapi"),
            S("YL09", "Yaek Lam Sali"), S("YL10", "Si Kritha"), S("YL11", "Hua Mak"), S("YL12", "Kalantan"),
            S("YL13", "Si Nut"), S("YL14", "Srinagarindra 38", "Si Nakharin 38"), S("YL15", "Suan Luang Rama IX", "Suan Luang Rama 9"),
            S("YL16", "Si Udom"), S("YL17", "Si Iam"), S("YL18", "Si La Salle"), S("YL19", "Si Bearing"),
            S("YL20", "Si Dan"), S("YL21", "Si Thepha"), S("YL22", "Thipphawan"), S("YL23", "Samrong"),
        ],
        "termini": ["Lat Phrao", "Samrong"],
    },
    {
        "id": "mrt_pink", "name": "MRT Pink Line", "short": "Pink", "system": "mrt_pink",
        "color": "E0569B", "textColor": "15171A", "pay": "Kreditkarte kontaktlos oder Rabbit Card",
        "speed": 33, "dwell": 0.6, "hours": ["06:00", "24:00"],
        "headway": {"peak": 5, "day": 8, "evening": 10, "night": 10},
        "fare": {"model": "linear", "base": 15, "step": 3, "max": 45, "estimate": True},
        "stations": [
            S("PK01", "Nonthaburi Civic Center", "Nonthaburi Civic Centre"), S("PK02", "Khae Rai"),
            S("PK03", "Sanambin Nam"), S("PK04", "Samakkhi"), S("PK05", "Royal Irrigation Department"),
            S("PK06", "Yaek Pak Kret"), S("PK07", "Pak Kret Bypass"), S("PK08", "Chaeng Watthana-Pak Kret 28", "Chaeng Watthana - Pak Kret 28"),
            S("PK09", "Si Rat"), S("PK10", "Mueang Thong Thani", "Muang Thong Thani"), S("PK11", "Chaeng Watthana 14"),
            S("PK12", "Government Complex"), S("PK13", "National Telecom"), S("PK14", "Lak Si"),
            S("PK15", "Rajabhat Phranakhon"), S("PK16", "Wat Phra Sri Mahathat", "Wat Phra Si Mahathat"),
            S("PK17", "Ram Inthra 3"), S("PK18", "Lat Pla Khao"), S("PK19", "Ram Inthra Kor Mor 4", "Ram Inthra Km. 4"),
            S("PK20", "Maiyalap"), S("PK21", "Vacharaphol", "Watcharaphon"), S("PK22", "Ram Inthra Kor Mor 6", "Ram Inthra Km. 6"),
            S("PK23", "Khu Bon"), S("PK24", "Ram Inthra Kor Mor 9", "Ram Inthra Km. 9"),
            S("PK25", "Outer Ring Road-Ram Inthra", "Outer Ring Road - Ram Inthra"), S("PK26", "Nopparat"),
            S("PK27", "Bang Chan"), S("PK28", "Setthabutbamphen"), S("PK29", "Min Buri Market"), S("PK30", "Min Buri"),
        ],
        "branches": [{"from": "PK10", "stations": [S("MT01", "Impact Muang Thong Thani", "Impact"), S("MT02", "Lake Muang Thong Thani")]}],
        "termini": ["Nonthaburi Civic Center", "Min Buri"],
    },
    {
        "id": "arl", "name": "Airport Rail Link", "short": "ARL", "system": "arl",
        "color": "C4122F", "textColor": "FFFFFF", "pay": "Kreditkarte kontaktlos oder Token",
        "speed": 80, "dwell": 0.7, "hours": ["05:30", "24:00"],
        "headway": {"peak": 10, "day": 13, "evening": 13, "night": 15},
        "fare": {"model": "linear", "base": 15, "step": 5, "max": 45},
        "stations": [
            S("A1", "Suvarnabhumi", "Suvarnabhumi Airport"), S("A2", "Lat Krabang"), S("A3", "Ban Thap Chang"),
            S("A4", "Hua Mak"), S("A5", "Ramkhamhaeng"), S("A6", "Makkasan"), S("A7", "Ratchaprarop"),
            S("A8", "Phaya Thai"),
        ],
        "termini": ["Suvarnabhumi", "Phaya Thai"],
    },
    {
        "id": "srt_dark_red", "name": "SRT Dark Red Line", "short": "Red", "system": "srt_red",
        "color": "8A1C22", "textColor": "FFFFFF", "pay": "Kreditkarte kontaktlos oder Ticket",
        "speed": 75, "dwell": 0.7, "hours": ["05:30", "24:00"],
        "headway": {"peak": 12, "day": 15, "evening": 15, "night": 20},
        "fare": {"model": "perkm", "base": 12, "perKm": 1.5, "max": 42},
        "stations": [
            S("RN01", "Krung Thep Aphiwat", "Bang Sue Grand", "Krung Thep Aphiwat Central Terminal"),
            S("RN02", "Chatuchak"), S("RN03", "Wat Samian Nari"), S("RN04", "Bang Khen"),
            S("RN05", "Thung Song Hong"), S("RN06", "Lak Si"), S("RN07", "Kan Kheha"),
            S("RN08", "Don Mueang"), S("RN09", "Lak Hok"), S("RN10", "Rangsit"),
        ],
        "termini": ["Krung Thep Aphiwat", "Rangsit"],
    },
]

# Umstiege zwischen Linien (Fußweg in Minuten, ungefähre Werte)
TRANSFERS = [
    ("bts_sukhumvit:CEN", "bts_silom:CEN", 2, "Gleicher Bahnsteig-Komplex, Ebene wechseln"),
    ("bts_silom:S7", "bts_gold:G1", 4, "Über die Verbindungsbrücke"),
    ("bts_sukhumvit:N2", "arl:A8", 5, "Skywalk zwischen BTS und ARL"),
    ("bts_sukhumvit:N8", "mrt_blue:BL13", 5, "Mo Chit ↔ Chatuchak Park"),
    ("bts_sukhumvit:N9", "mrt_blue:BL14", 5, "Ha Yaek Lat Phrao ↔ Phahon Yothin"),
    ("bts_sukhumvit:E4", "mrt_blue:BL22", 4, "Asok ↔ Sukhumvit"),
    ("bts_silom:S2", "mrt_blue:BL26", 4, "Sala Daeng ↔ Si Lom"),
    ("bts_silom:S12", "mrt_blue:BL34", 4, "Bang Wa BTS ↔ MRT"),
    ("arl:A6", "mrt_blue:BL21", 7, "Makkasan ↔ Phetchaburi, überdachter Gang"),
    ("mrt_blue:BL10", "mrt_purple:PP16", 3, "Tao Poon"),
    ("mrt_blue:BL11", "srt_dark_red:RN01", 7, "Bang Sue ↔ Krung Thep Aphiwat"),
    ("mrt_blue:BL15", "mrt_yellow:YL01", 5, "Lat Phrao"),
    ("mrt_purple:PP11", "mrt_pink:PK01", 4, "Nonthaburi Civic Center"),
    ("bts_sukhumvit:N17", "mrt_pink:PK16", 5, "Wat Phra Sri Mahathat"),
    ("mrt_pink:PK14", "srt_dark_red:RN06", 5, "Lak Si"),
    ("bts_sukhumvit:E15", "mrt_yellow:YL23", 4, "Samrong"),
    ("arl:A4", "mrt_yellow:YL11", 5, "Hua Mak"),
    ("bts_sukhumvit:N8", "srt_dark_red:RN02", 12, "Mo Chit ↔ Chatuchak (SRT), längerer Fußweg"),
]

# BTS: Kernstrecke vs. Verlängerungen (für das Tarifmodell)
BTS_CORE = {
    "bts_sukhumvit": ["N8", "N7", "N5", "N4", "N3", "N2", "N1", "CEN", "E1", "E2", "E3", "E4", "E5", "E6", "E7", "E8", "E9"],
    "bts_silom": ["W1", "CEN", "S1", "S2", "S3", "S4", "S5", "S6", "S7", "S8"],
}
BTS_FARE = {
    "coreTable": [17, 25, 28, 32, 35, 40, 43, 47],
    "extBase": 17, "extStep": 2, "extMax": 45, "silomExtMax": 24, "cap": 65,
}

# ---------------------------------------------------------------- OSM
BBOX = (13.40, 100.20, 14.15, 100.95)
OVERPASS = [
    "https://overpass-api.de/api/interpreter",
    "https://overpass.kumi.systems/api/interpreter",
    "https://overpass.private.coffee/api/interpreter",
]
QUERY = """[out:json][timeout:180];
(
  node["railway"~"^(station|halt)$"]({s},{w},{n},{e});
  way["railway"~"^(station|halt)$"]({s},{w},{n},{e});
  node["public_transport"="station"]({s},{w},{n},{e});
  way["public_transport"="station"]({s},{w},{n},{e});
  relation["public_transport"="stop_area"]({s},{w},{n},{e});
);
out center tags;"""


def fetch_osm():
    q = QUERY.format(s=BBOX[0], w=BBOX[1], n=BBOX[2], e=BBOX[3])
    data = urllib.parse.urlencode({"data": q}).encode()
    last = None
    for url in OVERPASS:
        for attempt in range(2):
            try:
                req = urllib.request.Request(url, data=data, headers={"User-Agent": "RotfaiBKK-build/1.0 (github.com/maebx-cmd/RotfaiBKK)"})
                with urllib.request.urlopen(req, timeout=240) as r:
                    js = json.load(r)
                els = js.get("elements", [])
                if len(els) > 100:
                    print(f"OSM: {len(els)} Elemente von {url}")
                    return els
                last = f"zu wenige Elemente ({len(els)}) von {url}"
            except Exception as ex:  # noqa
                last = f"{url}: {ex}"
                print("Overpass-Fehler:", last)
                time.sleep(5)
    raise RuntimeError(last)


def norm(s):
    s = (s or "").lower()
    s = re.sub(r"\((.*?)\)", " ", s)
    for w in ["bts", "mrt", "srt", "arl", "airport rail link", "station", "skytrain", "stop area", "monorail",
              "red line", "pink line", "yellow line", "purple line", "blue line", "green line", "gold line"]:
        s = s.replace(w, " ")
    s = s.replace("-", " ").replace(".", " ").replace("'", "")
    return re.sub(r"\s+", "", s)


SYSTEM_HINTS = {
    "bts": ["bts", "skytrain", "green line", "bangkok mass transit system"],
    "gold": ["gold", "bts"],
    "mrt_blue": ["blue", "mrt", "bem", "metropolitan"],
    "mrt_purple": ["purple", "mrt", "bem"],
    "mrt_yellow": ["yellow", "monorail", "ebm"],
    "mrt_pink": ["pink", "monorail", "nbm"],
    "arl": ["airport rail link", "arl", "airport link"],
    "srt_red": ["red line", "srt red", "red", "srtet"],
}


def candidates(elements):
    out = []
    for el in elements:
        t = el.get("tags", {})
        lat = el.get("lat") or (el.get("center") or {}).get("lat")
        lon = el.get("lon") or (el.get("center") or {}).get("lon")
        if lat is None or lon is None:
            continue
        names = [t.get(k) for k in ("name:en", "name", "official_name:en", "alt_name:en", "old_name:en", "int_name") if t.get(k)]
        th = t.get("name:th") or (t.get("name") if re.search(r"[\u0E00-\u0E7F]", t.get("name", "")) else None)
        if th:
            th = re.sub(r"\s*\(.*?\)\s*", "", th)
            th = re.sub(r"^สถานี\s*", "", th).strip() or None
        refs = set()
        for k in ("ref", "ref:bts", "ref:mrt", "ref:srt", "railway:ref", "local_ref"):
            for r in (t.get(k) or "").replace(",", ";").split(";"):
                r = r.strip().upper().replace(" ", "")
                if r:
                    refs.add(r)
        blob = " ".join(str(v) for k, v in t.items() if k in ("network", "operator", "line", "station", "name", "name:en", "railway", "subway", "monorail", "light_rail", "train")).lower()
        out.append({"lat": lat, "lon": lon, "names": [norm(n) for n in names], "rawname": names[0] if names else "",
                    "th": th, "refs": refs, "blob": blob, "kind": el.get("type")})
    return out


def dist_km(a, b):
    la1, lo1, la2, lo2 = map(math.radians, (a[0], a[1], b[0], b[1]))
    h = math.sin((la2 - la1) / 2) ** 2 + math.cos(la1) * math.cos(la2) * math.sin((lo2 - lo1) / 2) ** 2
    return 2 * 6371 * math.asin(math.sqrt(h))


def ref_variants(code):
    v = {code}
    m = re.match(r"^([A-Z]+)0*(\d+)$", code)
    if m:
        v.add(f"{m.group(1)}{int(m.group(2))}")
        v.add(f"{m.group(1)}{int(m.group(2)):02d}")
    return v


def match_line(line, stations, cands, report):
    hints = SYSTEM_HINTS.get(line["system"], [])
    res = {}
    # Pass 1: Ref
    for st in stations:
        vs = ref_variants(st["code"])
        names = {norm(st["name"])} | {norm(a) for a in st["alt"]}
        hits = [c for c in cands if c["refs"] & vs]
        if len(hits) > 1:
            named = [c for c in hits if set(c["names"]) & names]
            if named:
                hits = named
        if hits:
            hits.sort(key=lambda c: (0 if any(h in c["blob"] for h in hints) else 1, 0 if c["kind"] == "node" else 1))
            res[st["code"]] = hits[0]
    # Pass 2: Name (nahe an bereits gefundenen Nachbarn)
    for i, st in enumerate(stations):
        if st["code"] in res:
            continue
        names = {norm(st["name"])} | {norm(a) for a in st["alt"]}
        hits = [c for c in cands if set(c["names"]) & names]
        if not hits:
            hits = [c for c in cands if any(n and (n in cn or cn in n) and min(len(n), len(cn)) >= 5 for n in names for cn in c["names"])]
        if not hits:
            continue
        neigh = [res[s["code"]] for s in stations[max(0, i - 2):i + 3] if s["code"] in res]
        def score(c):
            sys_bonus = 0 if any(h in c["blob"] for h in hints) else 3
            d = min((dist_km((c["lat"], c["lon"]), (n["lat"], n["lon"])) for n in neigh), default=0)
            return sys_bonus + d
        hits.sort(key=score)
        best = hits[0]
        if neigh and min(dist_km((best["lat"], best["lon"]), (n["lat"], n["lon"])) for n in neigh) > 12:
            report.append(f"  ! {line['id']} {st['code']} {st['name']}: Treffer zu weit weg, verworfen")
            continue
        res[st["code"]] = best
    return res


def interpolate(stations, coords):
    known = [i for i, s in enumerate(stations) if s["code"] in coords]
    for i, s in enumerate(stations):
        if s["code"] in coords:
            continue
        lo = max([k for k in known if k < i], default=None)
        hi = min([k for k in known if k > i], default=None)
        if lo is None and hi is None:
            continue
        if lo is None or hi is None:
            k = lo if lo is not None else hi
            coords[s["code"]] = dict(coords[stations[k]["code"]], estimated=True)
            continue
        f = (i - lo) / (hi - lo)
        a, b = coords[stations[lo]["code"]], coords[stations[hi]["code"]]
        coords[s["code"]] = {"lat": a["lat"] + (b["lat"] - a["lat"]) * f, "lon": a["lon"] + (b["lon"] - a["lon"]) * f,
                             "th": None, "estimated": True}


def main():
    offline = "--offline" in sys.argv
    report_path = None
    if "--report" in sys.argv:
        report_path = sys.argv[sys.argv.index("--report") + 1]
    report = []

    prev = {}
    if os.path.exists(OUT):
        with open(OUT) as f:
            for s in json.load(f).get("stations", []):
                prev[s["id"]] = s

    cands = None
    if not offline:
        try:
            els = fetch_osm()
            with open(CACHE, "w") as f:
                json.dump(els, f)
            cands = candidates(els)
        except Exception as ex:
            report.append(f"OSM nicht erreichbar: {ex}")
    if cands is None and os.path.exists(CACHE):
        with open(CACHE) as f:
            cands = candidates(json.load(f))
        report.append("OSM-Cache verwendet")

    stations_out, lines_out, edges = [], [], []
    for line in LINES:
        seqs = [line["stations"]]
        for br in line.get("branches", []):
            seqs.append([next(s for s in line["stations"] if s["code"] == br["from"])] + br["stations"])
        allst = [s for seq in seqs for s in seq]
        coords = {}
        if cands:
            for seq in seqs:
                for code, c in match_line(line, seq, cands, report).items():
                    coords[code] = {"lat": c["lat"], "lon": c["lon"], "th": c["th"], "osm": c["rawname"]}
        for s in allst:
            sid = f"{line['id']}:{s['code']}"
            if s["code"] not in coords and sid in prev and not prev[sid].get("estimated"):
                coords[s["code"]] = {"lat": prev[sid]["lat"], "lon": prev[sid]["lon"], "th": prev[sid].get("nameTh")}
        missing = [s["code"] for s in allst if s["code"] not in coords]
        for seq in seqs:
            interpolate(seq, coords)
        report.append(f"{line['id']}: {len(allst) - len(missing)}/{len(allst)} aus OSM" + (f", geschätzt: {', '.join(missing)}" if missing else ""))

        seen = set()
        for s in allst:
            if s["code"] in seen:
                continue
            seen.add(s["code"])
            c = coords.get(s["code"])
            if not c:
                raise SystemExit(f"Keine Koordinate für {line['id']} {s['code']} – Build abgebrochen")
            stations_out.append({
                "id": f"{line['id']}:{s['code']}", "line": line["id"], "code": s["code"], "name": s["name"],
                "nameTh": c.get("th"), "lat": round(c["lat"], 6), "lon": round(c["lon"], 6),
                **({"estimated": True} if c.get("estimated") else {}),
            })
        # Kanten
        for seq in seqs:
            for a, b in zip(seq, seq[1:]):
                edges.append([line, a["code"], b["code"], coords])
        for a, b in line.get("extraEdges", []):
            edges.append([line, a, b, coords])

        lines_out.append({k: line[k] for k in ("id", "name", "short", "system", "color", "textColor", "pay", "hours", "headway", "fare", "termini")}
                         | {"stations": [s["code"] for s in line["stations"]],
                            "branches": [{"from": br["from"], "stations": [s["code"] for s in br["stations"]]} for br in line.get("branches", [])]})

    # Kanten mit Fahrzeit und Distanz
    edge_out = []
    for line, a, b, coords in edges:
        ca, cb = coords[a], coords[b]
        km = dist_km((ca["lat"], ca["lon"]), (cb["lat"], cb["lon"])) * 1.08
        minutes = km / line["speed"] * 60 + line["dwell"]
        minutes = max(1.2, minutes)
        edge_out.append({"line": line["id"], "from": f"{line['id']}:{a}", "to": f"{line['id']}:{b}",
                         "minutes": round(minutes, 2), "km": round(km, 3)})
        if km > 9:
            report.append(f"  ! Lange Kante {line['id']} {a}-{b}: {km:.1f} km – bitte prüfen")
        if km < 0.25:
            report.append(f"  ! Sehr kurze Kante {line['id']} {a}-{b}: {km:.2f} km – bitte prüfen")

    transfers_out = []
    ids = {s["id"] for s in stations_out}
    for a, b, mins, note in TRANSFERS:
        if a in ids and b in ids:
            transfers_out.append({"from": a, "to": b, "minutes": mins, "note": note})
        else:
            report.append(f"  ! Umstieg {a} – {b}: Station fehlt")

    net = {
        "version": time.strftime("%Y-%m-%d"),
        "source": "Stationen: © OpenStreetMap-Mitwirkende (ODbL). Tarife, Takte, Betriebszeiten: eigene Zusammenstellung (Stand Dez. 2026), Näherungswerte.",
        "lines": lines_out, "stations": stations_out, "edges": edge_out, "transfers": transfers_out,
        "btsCore": BTS_CORE, "btsFare": BTS_FARE,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w") as f:
        json.dump(net, f, ensure_ascii=False, indent=1)
    est = sum(1 for s in stations_out if s.get("estimated"))
    report.insert(0, f"network.json: {len(stations_out)} Stationen, {len(edge_out)} Kanten, {len(transfers_out)} Umstiege, geschätzt: {est}")
    text = "\n".join(report)
    print(text)
    if report_path:
        with open(report_path, "w") as f:
            f.write(text + "\n")
    if est > 20:
        raise SystemExit("Zu viele geschätzte Koordinaten – OSM-Abgleich prüfen")


if __name__ == "__main__":
    main()

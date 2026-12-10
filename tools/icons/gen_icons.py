#!/usr/bin/env python3
"""Generuje katalog ikon Pracy dla Windows (src/icons.js) i iPhone'a (Shared/TaskIcons.swift).
Źródło: master.txt (id|tytuł|grupa|Tabler|SF Symbol). Rysunki Windows: Tabler Icons (MIT)."""
import json, re, sys, collections
TABLER, WIN, IOS = sys.argv[1], sys.argv[2], sys.argv[3]
HERE = __file__.rsplit('/', 1)[0]
GROUP = {'E': 'Elektryka', 'TC': 'Teletechnika: CCTV i domofony', 'TA': 'Teletechnika: alarm i kontrola dostępu',
         'TS': 'Teletechnika: SSP i ppoż.', 'IT': 'Informatyka i sieci', 'RTV': 'RTV / SAT',
         'A': 'Automatyka, BMS i HVAC', 'S': 'Serwis i organizacja'}
ORDER = list(GROUP.values())
BASE = {
 'E': 'bolt plug panel breaker light meter ground battery solar cable rcd spd pwp ats transformer generator inverter motor contactor fuse terminal junction tray emergency-light luxmeter clampmeter insulation energy-meter ev-charge power-supply surge-test phase',
 'TC': 'camera dome nvr monitor intercom ptz bullet-cam thermal-cam lpr camera-ir hdd video-wall audio video-intercom',
 'TA': 'shield siren sensor keypad key card lock door alarm-panel dual-pir reed glass-break panic alarm-expander gsm-alarm alarm-battery maglock exit-button break-glass door-controller biometric turnstile gate-drive',
 'TS': 'fire smoke rop extinguisher fire-panel heat-detector multi-detector beam-detector aspiration fire-sounder fire-strobe fire-io loop-isolator fire-damper smoke-vent fire-door dso hydrant sprinkler evacuation',
 'IT': 'network switch router server fiber nas rack patchpanel rj45 poe-injector sfp ont odf splicer otdr lan-test access-point lte ip-address vpn firewall laptop software',
 'RTV': 'radio dish',
 'A': 'gear device relay fan thermo drop gas hmi scada modbus bacnet knx io-module analog digital actuator valve pump ahu chiller heat-pump pressure humidity co2 flow vav freon',
 'S': 'tools inspection alert phone truck house cart clean task drill ladder helmet documentation blueprint warranty plumbing garden car-service paint appliance payment delivery-box clock-task'}
HOME_REMOVE = set('light plug battery fan thermo drop key lock door router camera intercom gate-drive heat-pump solar ev-charge documentation laptop software alert inspection'.split())
rows = [l.split('|') for l in open(HERE + '/master.txt', encoding='utf8').read().splitlines() if l and not l.startswith('#')]
nodes = json.load(open(TABLER))
def svg(name):
    out = []
    for tag, attrs in nodes[name]:
        if attrs.get('stroke') == 'none': continue
        out.append('<' + tag + ''.join(' %s="%s"' % (k, v) for k, v in attrs.items() if k != 'key') + '/>')
    return ''.join(out)
groups = {}
for code, ids in BASE.items():
    for i in ids.split(): groups[i] = GROUP[code]
for r in rows: groups[r[0]] = GROUP[r[2]]

# ---------- Windows ----------
w = open(WIN, encoding='utf8').read()
start = w.index('  // Extended technical catalog')
end = w.index('  catalog["universal"]')
gen = ['  // Rozszerzony katalog Pracy — wygenerowany przez tools/icons/gen_icons.py (rysunki: Tabler Icons, MIT). ID wspólne z iPhonem.']
for r in rows:
    gen.append('  catalog[%s]=%s;paths[%s]=%s;' % (json.dumps(r[0]), json.dumps(r[1], ensure_ascii=False), json.dumps(r[0]), json.dumps(svg(r[3]))))
gen.append('  Object.assign(groups,%s);' % json.dumps(groups, ensure_ascii=False))
gen.append('  for(const id of %s)delete homeGroups[id];' % json.dumps(sorted(HOME_REMOVE)))
gen.append('  const workGroups=%s;' % json.dumps(ORDER, ensure_ascii=False))
w = w[:start] + '\n'.join(gen) + '\n' + w[end:]
w = re.sub(r"const pickerGroup=\(id,workspace,selected\)=>.*?;\n",
           "const pickerGroup=(id,workspace,selected)=>id==='universal'?'Uniwersalne':workspace==='Dom'?(homeGroups[id]||(id===selected?'Dotychczasowa ikona':null)):!id.startsWith('home-')?(groups[id]||(id===selected?'Dotychczasowa ikona':null)):id===selected?'Dotychczasowa ikona':null;\n", w, flags=re.S)
w = w.replace('window.Icons={catalog,groups,homeGroups,pickerGroup,', 'window.Icons={catalog,groups,homeGroups,workGroups,pickerGroup,')
open(WIN, 'w', encoding='utf8').write(w)

# ---------- iOS ----------
s = open(IOS, encoding='utf8').read()
sym = {r[0]: r[4] for r in rows}
sym.update({a: b for a, b in (l.split('|') for l in open(HERE + '/base_sf.txt', encoding='utf8').read().splitlines() if l and not l.startswith('#'))})
known = set()
def fix(m):
    known.add(m.group(1))
    return '.init(id: "%s", title: "%s", symbol: "%s")' % (m.group(1), m.group(2), sym.get(m.group(1), m.group(3)))
s = re.sub(r'\.init\(id: "([^"]+)", title: "([^"]+)", symbol: "([^"]+)"\)', fix, s)
extra = ''.join('        .init(id: "%s", title: "%s", symbol: "%s"),\n' % (r[0], r[1], sym.get(r[0], r[4])) for r in rows if r[0] not in known)
anchor = s.index('    ]\n    static let categories')
s = s[:anchor] + extra + s[anchor:]
s = re.sub(r'    static let categories = \[[^\n]*\]', '    static let categories = [' + ', '.join('"%s"' % g for g in ORDER) + ']', s)
gstart = s.index('    static let groups: [String: String] = [')
gend = s.index('    ]\n', gstart) + 6
s = s[:gstart] + '    static let groups: [String: String] = [\n' + ''.join('        "%s": "%s",\n' % (k, v) for k, v in groups.items()) + '    ]\n' + s[gend:]
hstart = s.index('    static let homeGroups: [String: String] = [')
hend = s.index('    ]\n', hstart)
block = s[hstart:hend]
block = '\n'.join(l for l in block.split('\n') if not (re.match(r'\s+"([^"]+)":', l) and re.match(r'\s+"([^"]+)":', l).group(1) in HOME_REMOVE))
s = s[:hstart] + block + s[hend:]
s = s.replace('return groups[id] == "Serwis i Dom" ? "Serwis i organizacja" : groups[id]', 'return groups[id] ?? (id == selected ? "Dotychczasowa ikona" : nil)')
s = s.replace('categories.map { $0 == "Serwis i Dom" ? "Serwis i organizacja" : $0 }', 'categories')
open(IOS, 'w', encoding='utf8').write(s)
syms = collections.Counter(re.findall(r'symbol: "([^"]+)"\)', s))
print('iOS options:', sum(syms.values()), 'unique symbols:', len(syms))

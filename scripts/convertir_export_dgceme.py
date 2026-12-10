"""Convierte el export de DGCEME («Nichos Vencidos y Por Vencer Unificado», hojas Vencidos y Por vencer) a la
«Base de trabajo nichos» que importa el CRM (Importar › Base DGCEME). Un registro por nicho (cementerio + tipo + ubicación).
Uso: primero pasar el Excel a JSON {hoja: {H: encabezados, R: filas}} en /tmp/nueva/n.json; ajustar CORTE.
"""
import json, re, collections, datetime as dt, csv
C = collections.Counter
CORTE = dt.date(2026, 12, 10)
MESES = ['ene','feb','mar','abr','may','jun','jul','ago','sep','oct','nov','dic']
D = json.load(open('/tmp/nueva/n.json'))
PREF = {'Chacarita': 'CHA', 'Flores': 'FLO', 'Recoleta': 'REC'}
TIPO_ID = {'Ataúd': '', '1 o 2 restos': 'UR-', 'Varios Restos': 'VR-', 'Cenizas': 'CZ-'}
TIPO_TXT = {'Ataúd': 'Ataúd', '1 o 2 restos': '1 o 2 restos', 'Varios Restos': 'Varios restos', 'Cenizas': 'Cenizas'}
RELLENO = re.compile(r'^(no|sin)[._-]?(declara|posee|tiene|informa|mail|correo|dato|aporta|registra|figura)|^(nodeclara|noposee|notiene|noinforma|sinmail|nomail|ninguno)@', re.I)
COCHERIA = re.compile(r'cocheri|funebr|sepelio|casa ?velatoria', re.I)
GENERICO = re.compile(r'^(N\.?\s?N\.?|SIN DATOS?|S/D|DESCONOCID[OA]|PERPETU)', re.I)

def s(v): return '' if v is None else str(v).strip()
def fmt(d): return f'{d[8:10]}/{d[5:7]}/{d[0:4]}' if d else ''

filas = collections.defaultdict(list)
for hoja in ['Vencidos', 'Por vencer']:
    H = D[hoja]['H']; ix = {h: i for i, h in enumerate(H)}
    for r in D[hoja]['R']:
        f = {h: (r[i] if i < len(r) else None) for h, i in ix.items()}
        k = (s(f['nombre cementerio']), s(f['tipo nicho']), s(f['ubicacion']).upper())
        filas[k].append(f)

COLS = ['ID nicho', 'Cementerio', 'Sector', 'Tipo nicho', 'Ubicación', 'Estado', 'Fecha vto', 'Año vto', 'Días desde vto',
        'Fecha último pago', 'Último importe ($ nominal)', 'Cant. fallecidos', 'Fallecido/s', 'Apellido arrendatario',
        'Nombre arrendatario', 'Estado nombre', 'Tipo doc', 'Nro doc', 'Nro doc (original)', 'Estado DNI', 'Teléfono',
        'Tel usable', 'Mail', 'Mail usable', 'Contacto en origen', 'Domicilio', 'CP', 'Localidad', 'Observación datos',
        'Nro SICBA', 'Tel reforzado', 'Mail reforzado', 'Estado gestión', 'Fecha gestión', 'Responsable', 'Observaciones gestión']
salida = []; resumen = C(); obsC = C()
for (cem, tipo, ub), fs in filas.items():
    # El registro de referencia: el del vencimiento más nuevo y, dentro de eso, el del último pago
    fs.sort(key=lambda f: (s(f['fecha vto'])[:10], s(f['fecha pago'])[:10]), reverse=True)
    f = fs[0]
    vto = s(f['fecha vto'])[:10]; pago = s(f['fecha pago'])[:10]
    v = dt.date.fromisoformat(vto)
    estado = 'Vencido' if v < CORTE else f'Por vencer {MESES[v.month-1]}-{str(v.year)[2:]}'
    gal = ub.split('-')[0]
    sector = ('G' + gal) if cem == 'Chacarita' else gal
    # Fallecidos, sin repetir
    fal = []
    for x in fs:
        n = ', '.join(p for p in [s(x['apellido fallecido']), s(x['nombre fallecido'])] if p)
        if not n: continue
        ff = s(x['fecha fallecimiento'])[:10]
        n = n + (f' ({fmt(ff)})' if ff else '')
        if n not in fal: fal.append(n)
    ape, nom = s(f['apellido arrendatario']), s(f['nombre arrendatario'])
    arr = {(s(x['apellido arrendatario']), s(x['nombre arrendatario'])) for x in fs}
    est_nom = 'Sin nombre' if not ape and not nom else ('Nombre genérico' if GENERICO.search(ape) or GENERICO.search(nom) else 'Con nombre')
    doc_orig = s(f['nro documento']); doc = re.sub(r'\D', '', doc_orig).lstrip('0')
    if not doc or len(set(doc)) == 1: est_dni = 'Sin DNI'; doc = '' if not doc else doc
    elif 7 <= len(doc) <= 8: est_dni = 'Válido'
    elif len(doc) == 6: est_dni = 'Válido (6 dígitos)'
    else: est_dni = 'A revisar'
    tel = s(f['telefono']); dig = re.sub(r'\D', '', tel)
    tel_ok = 'Sí' if len(dig) >= 8 and len(set(dig)) > 1 else 'No'
    mail = s(f['correo electro']).lower()
    mail_ok = 'Sí' if re.match(r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$', mail) and not RELLENO.search(mail) and not COCHERIA.search(mail) else 'No'
    contacto = {('Sí','Sí'): 'Tel y mail', ('Sí','No'): 'Solo tel', ('No','Sí'): 'Solo mail', ('No','No'): 'Sin contacto'}[(tel_ok, mail_ok)]
    dom = ' '.join(p for p in [s(f['calle']), s(f['nro'])] if p)
    if s(f['piso']): dom += ' P' + s(f['piso'])
    if s(f['dpto']): dom += ' D' + s(f['dpto'])
    imp = f['tme importe a pagar']
    obs = []
    if pago and pago > vto: obs.append('Pago posterior al vencimiento')
    if imp in (None, 0, '', 0.0): obs.append('Sin importe')
    if est_nom == 'Nombre genérico' and re.search('PERPETU', ape + nom, re.I): obs.append('Registro genérico de perpetuidad')
    if len(arr) > 1: obs.append('Más de un arrendatario en origen (se tomó el del último pago)')
    for o in obs: obsC[o] += 1
    sit = 'Pago posterior' if 'Pago posterior al vencimiento' in obs else ('Por vencer' if estado != 'Vencido' else 'Vencido')
    resumen[(cem, TIPO_TXT[tipo], sit)] += 1
    salida.append([
        f'{PREF[cem]}-{TIPO_ID[tipo]}{ub}', cem, sector, TIPO_TXT[tipo], ub, estado, fmt(vto), v.year, (CORTE - v).days,
        fmt(pago), (imp if imp not in ('', None) else None), len(fal), ' / '.join(fal), ape, nom, est_nom, s(f['tipo doc']),
        doc, doc_orig, est_dni, tel, tel_ok, mail, mail_ok, contacto, dom, s(f['dir cp']), s(f['localidad']), '; '.join(obs),
        '', '', '', '', '', '', ''])
salida.sort(key=lambda r: (r[1], r[3] != 'Ataúd', r[3], r[0]))
ids = C(r[0] for r in salida)
print('nichos', len(salida), 'IDs repetidos', sum(1 for v in ids.values() if v > 1))
print('observaciones', obsC)
json.dump({'H': COLS, 'R': salida, 'resumen': [[*k, v] for k, v in sorted(resumen.items())]}, open('/tmp/salida/base.json', 'w'), default=str)

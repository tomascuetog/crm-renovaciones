-- UT trimestral (historial oficial) y tarifas de arrendamiento y tasas de la Ley 6.928 Arancelaria 2026.
-- Fuente: «Cementerios DGCEME · Base de trabajo nichos», hojas «Unidad Tarifaria» y «Tarifas cementerios».

insert into public.unidad_tarifaria (trimestre, desde, hasta, valor, norma) values
  ('3T 2025', '2025-07-01', '2025-09-30', 717.98, 'Res. conjunta 2/SSHA/25'),
  ('4T 2025', '2025-10-01', '2025-12-31', 756.68, 'RESFC-2025-3-GCABA-SSHA'),
  ('1T 2026', '2026-01-01', '2026-03-31', 807.23, 'Res. conjunta 4/SSHA/25'),
  ('2T 2026', '2026-04-01', '2026-06-30', 858.32, 'Res. conjunta 1/SSHA/26'),
  ('3T 2026', '2026-07-01', '2026-09-30', 906.12, 'RESFC-2026-2-GCABA-SSHA'),
  ('4T 2026', '2026-10-01', '2026-12-31', 984.77, 'Res. 3/SSHA/26')
on conflict (trimestre) do nothing;

insert into public.tarifa_ley (articulo, item, concepto, alcance, cementerios, base_cobro, ut, aplica, fila_desde, fila_hasta) values
  -- Art. 39 · Arrendamiento de nichos para ataúd (la fila 7 en adelante se cobra como la 6, según los pagos registrados)
  ('Art. 39', '1.1.1.1', 'Nicho para ataúd en galerías, 1ª fila', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 36.25, 'nicho_ataud', 1, 1),
  ('Art. 39', '1.1.1.2', 'Nicho para ataúd en galerías, 2ª y 3ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 78.74, 'nicho_ataud', 2, 3),
  ('Art. 39', '1.1.1.3', 'Nicho para ataúd en galerías, 4ª fila', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 33.50, 'nicho_ataud', 4, 4),
  ('Art. 39', '1.1.1.4', 'Nicho para ataúd en galerías, 5ª fila', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 32.34, 'nicho_ataud', 5, 5),
  ('Art. 39', '1.1.1.5', 'Nicho para ataúd en galerías, 6ª fila (y 7ª)', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 26.39, 'nicho_ataud', 6, 99),
  ('Art. 39', '1.2.1', 'Nicho para ataúd, 1ª a 3ª filas', 'Recoleta', '{Recoleta}', 'Por año', 252.85, 'nicho_ataud', 1, 3),
  ('Art. 39', '1.2.2', 'Nicho para ataúd, 4ª fila', 'Recoleta', '{Recoleta}', 'Por año', 142.74, 'nicho_ataud', 4, 4),
  ('Art. 39', '1.2.3', 'Nicho para ataúd, 5ª fila', 'Recoleta', '{Recoleta}', 'Por año', 136.11, 'nicho_ataud', 5, 5),
  ('Art. 39', '1.2.4', 'Nicho para ataúd, 6ª fila (y 7ª)', 'Recoleta', '{Recoleta}', 'Por año', 81.12, 'nicho_ataud', 6, 99),
  -- Art. 39 · Nichos para urnas y cenizas
  ('Art. 39', '2.1.1.1', 'Nicho para una urna de uno o dos restos y/o cenizas, 1ª y 2ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 18.98, 'nicho_urna', 1, 2),
  ('Art. 39', '2.1.1.2', 'Nicho para una urna de uno o dos restos y/o cenizas, 3ª a 5ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 28.34, 'nicho_urna', 3, 5),
  ('Art. 39', '2.1.1.3', 'Nicho para una urna de uno o dos restos y/o cenizas, 6ª fila en adelante', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 14.30, 'nicho_urna', 6, 99),
  ('Art. 39', '2.1.2.1', 'Nicho para urnas de varios restos, 1ª fila', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 19.37, 'nicho_urna_varios', 1, 1),
  ('Art. 39', '2.1.2.2', 'Nicho para urnas de varios restos, 2ª y 3ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 35.75, 'nicho_urna_varios', 2, 3),
  ('Art. 39', '2.1.2.3', 'Nicho para urnas de varios restos, 4ª fila', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 23.66, 'nicho_urna_varios', 4, 4),
  ('Art. 39', '2.1.2.4', 'Nicho para urnas de varios restos, 5ª fila en adelante', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 18.98, 'nicho_urna_varios', 5, 99),
  ('Art. 39', '2.1.3.1', 'Nicho para cenizas, 1ª a 4ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 14.30, 'nicho_cenizas', 1, 4),
  ('Art. 39', '2.1.3.2', 'Nicho para cenizas, 5ª a 9ª filas', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 19.37, 'nicho_cenizas', 5, 9),
  ('Art. 39', '2.1.3.3', 'Nicho para cenizas, 10ª fila en adelante', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por año', 9.23, 'nicho_cenizas', 10, 99),
  ('Art. 39', '2.2.1', 'Nicho para urnas (única)', 'Recoleta', '{Recoleta}', 'Por año', 90.87, 'nicho_urna_recoleta', null, null),
  -- Art. 39 · Concesión de terrenos y subsuelo (por m²)
  ('Art. 39', '3.1', 'Concesión de terrenos y subsuelo (renovaciones, ampliación de bóvedas, sobrantes, subsuelo)', 'Recoleta', '{Recoleta}', 'Por m² por año', 53.56, 'terreno', null, null),
  ('Art. 39', '3.2.1', 'Concesión de terrenos y subsuelo, 1ª categoría (calles de 10 m o más)', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 24.05, 'terreno', null, null),
  ('Art. 39', '3.2.2', 'Concesión de terrenos y subsuelo, 2ª categoría (entre 4,30 m y menos de 10 m)', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 21.45, 'terreno', null, null),
  ('Art. 39', '3.2.3', 'Concesión de terrenos y subsuelo, 3ª categoría (menos de 4,30 m)', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 18.85, 'terreno', null, null),
  -- Art. 51 · Tasa de administración y mantenimiento de bóvedas o panteones (por m²)
  ('Art. 51', '5.1', 'Tasa de administración y mantenimiento de bóvedas o panteones', 'Recoleta', '{Recoleta}', 'Por m² por año', 34.08, 'tasa_boveda', null, null),
  ('Art. 51', '5.2.1', 'Tasa de administración y mantenimiento de bóvedas o panteones, 1ª categoría', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 19.58, 'tasa_boveda', null, null),
  ('Art. 51', '5.2.2', 'Tasa de administración y mantenimiento de bóvedas o panteones, 2ª categoría', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 15.95, 'tasa_boveda', null, null),
  ('Art. 51', '5.2.3', 'Tasa de administración y mantenimiento de bóvedas o panteones, 3ª categoría', 'Chacarita y Flores', '{Chacarita,Flores}', 'Por m² por año', 13.78, 'tasa_boveda', null, null)
on conflict (ley, articulo, item) do nothing;

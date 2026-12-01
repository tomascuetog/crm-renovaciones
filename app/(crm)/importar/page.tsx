'use client';
import { useState } from 'react';
import ImportarDgceme from './ImportarDgceme';
import ImportarGenerico from './ImportarGenerico';
import ImportarLlamados from './ImportarLlamados';

export default function Importar() {
  const [tipo, setTipo] = useState<'dgceme' | 'llamados' | 'generico'>('dgceme');
  return (
    <>
      <div className="filters">
        <span className="f">Tipo de archivo</span>
        <div className="seg" role="group" aria-label="Tipo de archivo">
          <button type="button" aria-pressed={tipo === 'dgceme'} onClick={() => setTipo('dgceme')}>Base DGCEME (padrón de nichos)</button>
          <button type="button" aria-pressed={tipo === 'llamados'} onClick={() => setTipo('llamados')}>Planilla de llamados</button>
          <button type="button" aria-pressed={tipo === 'generico'} onClick={() => setTipo('generico')}>Otro export (asignar columnas)</button>
        </div>
      </div>
      {tipo === 'dgceme' ? <ImportarDgceme /> : tipo === 'llamados' ? <ImportarLlamados /> : <ImportarGenerico />}
    </>
  );
}

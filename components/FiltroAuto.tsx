'use client';
import { useRouter, useSearchParams } from 'next/navigation';

type Opcion = { id: number; nombre: string };

export default function FiltroAuto({ nombre, etiqueta, opciones }: { nombre: string; etiqueta: string; opciones: Opcion[] }) {
  const router = useRouter();
  const sp = useSearchParams();
  const valor = sp.get(nombre) ?? '';
  return (
    <label className="f">{etiqueta}
      <select value={valor} onChange={(e) => {
        const p = new URLSearchParams(sp.toString());
        if (e.target.value) p.set(nombre, e.target.value); else p.delete(nombre);
        router.push('?' + p.toString());
      }}>
        <option value="">Todos</option>
        {opciones.map((o) => <option key={o.id} value={o.id}>{o.nombre}</option>)}
      </select>
    </label>
  );
}

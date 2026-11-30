'use client';
import Link from 'next/link';
import { usePathname } from 'next/navigation';

const TABS = [
  { href: '/', label: 'Tablero' },
  { href: '/deudores', label: 'Deudores' },
  { href: '/vencimientos', label: 'Próximos vencimientos' },
  { href: '/analisis', label: 'Análisis deuda' },
  { href: '/tarifas', label: 'Tarifas' },
];

export default function Nav() {
  const path = usePathname();
  return (
    <nav className="tabsbar" aria-label="Secciones">
      <div className="ptabs">
        {TABS.map((t) => (
          <Link key={t.href} href={t.href} aria-current={(t.href === '/' ? path === '/' : path.startsWith(t.href)) ? 'page' : undefined}>{t.label}</Link>
        ))}
      </div>
    </nav>
  );
}

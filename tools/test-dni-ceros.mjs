// Prueba el error de los ceros del DNI: Sheets guarda "007152878" como 7152878,
// y la búsqueda exacta no la encontraba, así que CADA guardado de la paciente
// añadía una fila nueva (Arteaga Martínez Miriam llegó a tener 22).
//
//   node tools/test-dni-ceros.mjs
//
// No usa el respaldo diario: la paciente es inventada y la hoja es la copia
// guardada en respaldos-wichanzao/2026-09-29_1509/hojas.
import fs from 'fs';
import path from 'path';
import { Hoja, cargar } from './emulador-apps-script.mjs';

const HOJAS = 'C:/Proyectos/respaldos-wichanzao/2026-09-29_1509/hojas';
const gs = fs.readFileSync('google/apps-script-sync.gs', 'utf8');
const hojaJson = f => new Hoja(JSON.parse(fs.readFileSync(path.join(HOJAS, f), 'utf8')).map(r => r.map(v => (v && v.__d) ? new Date(v.__d + 'T12:00:00Z') : v)));
const ANT = '1nEBcVRH1o3_9luexxiV_ur-CupmRX_H6qeNn4BElxzU|HOSPITAL LAREDO';
const CG = '1XsoXl-4mv0CY1sSYi7MrLmf671rvoWC6Uf9xfXLngkc|HOSPITAL LAREDO';
const OFI = '1IoT5KGuTcT83ZLyHh4SrLR4yhbFjIKkI|LISTA_ESPERA_QX';

let fallas = 0;
const ver = (d, ok, x) => { if (!ok) fallas++; console.log((ok ? '  OK    ' : '  FALLA ') + d + (x !== undefined ? '   ->  ' + x : '')); };

const miriam = { id: 'm-1', servicio: 'ginecologia', dni: '007152878', nombre: 'Arteaga Martínez Miriam', edad: 52, sexo: 'Femenino',
  telefono: '921949124', tipo_seguro: 'SIS', hcl: '007152878', estado: 'programada', diagnostico: 'Adenomiosis', doctor: 'Dr Carbonell', id_registro: 44 };

const G0 = cargar(gs, { hojas: {}, db: [], activos: [] });
const cab = ['ID registro'].concat(Object.keys(G0.buildValuesNew(miriam)));
const e = {
  hojas: { [ANT]: hojaJson('gineco-hoja-antigua.json'), [CG]: hojaJson('cirugia-general.json'), [OFI]: new Hoja([cab]) },
  db: [miriam], activos: ['ginecologia'], hoy: '2026-11-19',
  sesiones: { 'jwt-gine': 'u-gine' },
  workers: [{ id: 'u-gine', name: 'Interna', rol: 'medico', servicio: 'ginecologia', is_admin: false, aprobado: true }]
};
const G = cargar(gs, e);
const ant = e.hojas[ANT];
const cuenta = (dni, hoja = ant) => hoja.f.filter(r => r.some(v => /^\d+$/.test(String(v).trim()) && String(v).trim().replace(/^0+/, '') === dni)
  && r.some(v => /arteaga|morales/i.test(String(v)))).length;

console.log('dniClave_');
ver('"007152878" y 7152878 son el mismo', G.dniClave_('007152878') === G.dniClave_(7152878));
ver('un DNI no numérico se deja igual', G.dniClave_(' ABC-1 ') === 'ABC-1');
ver('vacío no coincide con nada', G.dniClave_('') === '' && G.dniClave_(null) === '');

console.log('\nGUARDAR NO DUPLICA');
// El bloque que escribe la app: el del encabezado "ID registro".
const hdr = ant.f.findIndex(r => r.some(v => /^id registro$/i.test(String(v).trim())));
const cD = ant.f[hdr].findIndex(v => /^dni$/i.test(String(v).trim()));
const cN = ant.f[hdr].findIndex(v => /^apellidos y nombres completos$/i.test(String(v).trim()));
ver('el fixture tiene el bloque con encabezado ID registro', hdr >= 0 && cD > 0 && cN > 0, 'fila ' + (hdr + 1) + ', DNI col ' + (cD + 1) + ', nombre col ' + (cN + 1));
const molde = ant.f[hdr + 1];
const fila = (n, nombre, dni) => { const r = molde.slice(); r[0] = n; r[cN] = nombre; r[cD] = dni; return r; };
const base = ant.f.length;
ant.f.push(fila(44, 'Arteaga Martínez Miriam', 7152878));      // como la deja Sheets: número, sin ceros
const a = G.post({ jwt: 'jwt-gine', paciente: { id: 'm-1', dni: '007152878' } });
ver('guardar responde ok', a.ok === true, a.error || JSON.stringify(a).slice(0, 100));
G.post({ jwt: 'jwt-gine', paciente: { id: 'm-1', dni: '007152878' } }); G.post({ jwt: 'jwt-gine', paciente: { id: 'm-1', dni: '007152878' } });
ver('tras 3 guardados sigue 1 sola fila de Miriam', cuenta('7152878') === 1, cuenta('7152878') + ' fila(s)');
ver('no creció la hoja', ant.f.length === base + 1, ant.f.length + ' vs ' + (base + 1));

console.log('\nLIMPIAR LAS YA REPETIDAS');
for (let i = 0; i < 5; i++) ant.f.push(fila(44, 'Arteaga Martínez Miriam', 7152878));
for (let i = 0; i < 3; i++) { ant.f.push(fila(48, 'Morales Brizuela milagros', 2866656)); ant.f.push(fila(44, 'Arteaga Martínez Miriam', 7152878)); }
const antes = ant.f.length;
const inf = G.limpiarRepetidas_(true);
ver('en simulacro informa y NO borra', inf.length >= 1 && ant.f.length === antes, inf.join(' | '));
G.limpiarRepetidas_(false);
ver('Miriam queda en 1 fila', cuenta('7152878') === 1, cuenta('7152878') + '');
ver('Morales queda en 1 fila', cuenta('2866656') === 1, cuenta('2866656') + '');
ver('solo se quitaron las repetidas', ant.f.length === base + 2, ant.f.length + ' vs ' + (base + 2));
const otras = molde[cN];
ver('las demás pacientes siguen', ant.f.some(r => r[cN] === otras));
G.limpiarRepetidas_(false);
ver('repetirla no borra nada más', ant.f.length === base + 2);

console.log('\nOTRA PACIENTE CON EL MISMO DNI NO SE TOCA');
ant.f.push(fila(70, 'Arteaga Martínez Otra Persona', 7152878));
const n = ant.f.length;
G.limpiarRepetidas_(false);
ver('mismo DNI y nombre distinto: se conserva', ant.f.length === n);

console.log(fallas ? '\n' + fallas + ' FALLA(S)' : '\nTodo en orden.');
process.exit(fallas ? 1 : 0);

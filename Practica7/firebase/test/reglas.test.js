// Pruebas de las reglas de Firestore con el emulador (sin credenciales ni proyecto real).
//   npm test   →  firebase emulators:exec --only firestore --project demo-p7 "mocha test/*.test.js"
import { readFileSync } from 'node:fs';
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from '@firebase/rules-unit-testing';
import {
  collection,
  doc,
  getDoc,
  getDocs,
  serverTimestamp,
  setDoc,
  updateDoc,
  deleteDoc,
} from 'firebase/firestore';

let env;

const perfil = (extra = {}) => ({
  displayName: 'Ana',
  career: 'ISC',
  bio: 'Hola',
  createdAt: serverTimestamp(),
  updatedAt: serverTimestamp(),
  ...extra,
});

const ana = () => env.authenticatedContext('ana', { email: 'ana@example.com' }).firestore();
const beto = () => env.authenticatedContext('beto').firestore();
const admin = () => env.authenticatedContext('jefa', { admin: true }).firestore();
const anonimo = () => env.unauthenticatedContext().firestore();

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-p7',
    firestore: { rules: readFileSync('firestore.rules', 'utf8') },
  });
});

after(async () => {
  await env.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  // Datos que en producción escribe el backend con el Admin SDK (salta las reglas).
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users/beto'), { displayName: 'Beto', bio: 'privado', createdAt: 1, updatedAt: 1 });
    await setDoc(doc(db, 'users/ana'), { displayName: 'Ana', createdAt: 1, updatedAt: 1 });
    await setDoc(doc(db, 'users/ana/inbox/n1'), { title: 'Junta', body: 'Mañana', createdAt: 'x', readAt: null });
    await setDoc(doc(db, 'notifications/n1'), { title: 'Junta', recipients: ['ana'] });
    await setDoc(doc(db, 'notifications/n1/deliveries/ana'), { status: 'aceptada' });
    await setDoc(doc(db, 'devices/d1'), { uid: 'ana', token: 'secreto' });
  });
});

describe('Perfil', () => {
  it('el dueño crea su perfil con campos autorizados', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/ana')));
    await assertSucceeds(setDoc(doc(ana(), 'users/ana'), perfil()));
  });

  it('el dueño lee y edita su perfil', async () => {
    await assertSucceeds(getDoc(doc(ana(), 'users/ana')));
    await assertSucceeds(updateDoc(doc(ana(), 'users/ana'), { bio: 'Nueva', updatedAt: serverTimestamp() }));
  });

  it('rechaza la autoasignación de rol en el perfil', async () => {
    await assertFails(updateDoc(doc(ana(), 'users/ana'), { role: 'admin', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(ana(), 'users/ana'), { admin: true, updatedAt: serverTimestamp() }));
  });

  it('rechaza crear un perfil que ya trae rol', async () => {
    await env.withSecurityRulesDisabled((ctx) => deleteDoc(doc(ctx.firestore(), 'users/ana')));
    await assertFails(setDoc(doc(ana(), 'users/ana'), perfil({ role: 'admin' })));
  });

  it('rechaza leer o editar el perfil de otra persona', async () => {
    await assertFails(getDoc(doc(ana(), 'users/beto')));
    await assertFails(updateDoc(doc(ana(), 'users/beto'), { bio: 'x', updatedAt: serverTimestamp() }));
    await assertFails(setDoc(doc(ana(), 'users/beto'), perfil()));
  });

  it('el administrador tampoco lee perfiles completos ni lista usuarios', async () => {
    await assertFails(getDoc(doc(admin(), 'users/beto')));
    await assertFails(getDocs(collection(admin(), 'users')));
  });

  it('valida longitudes, tipos y la hora del servidor', async () => {
    const ref = doc(ana(), 'users/ana');
    await assertFails(updateDoc(ref, { displayName: '', updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { displayName: 'x'.repeat(41), updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { bio: 'x'.repeat(201), updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { career: 7, updatedAt: serverTimestamp() }));
    await assertFails(updateDoc(ref, { bio: 'sin hora' }));
    await assertFails(updateDoc(ref, { createdAt: serverTimestamp(), updatedAt: serverTimestamp() }));
  });

  it('nadie borra perfiles y un anónimo no lee nada', async () => {
    await assertFails(deleteDoc(doc(ana(), 'users/ana')));
    await assertFails(getDoc(doc(anonimo(), 'users/ana')));
  });
});

describe('Bandeja de notificaciones', () => {
  it('el destinatario lee su bandeja y marca como leído una vez', async () => {
    await assertSucceeds(getDocs(collection(ana(), 'users/ana/inbox')));
    await assertSucceeds(updateDoc(doc(ana(), 'users/ana/inbox/n1'), { readAt: serverTimestamp() }));
    await assertFails(updateDoc(doc(ana(), 'users/ana/inbox/n1'), { readAt: serverTimestamp() }));
  });

  it('no puede alterar el contenido ni crear avisos', async () => {
    await assertFails(updateDoc(doc(ana(), 'users/ana/inbox/n1'), { title: 'Falso' }));
    await assertFails(setDoc(doc(ana(), 'users/ana/inbox/n2'), { title: 'x', readAt: null }));
    await assertFails(deleteDoc(doc(ana(), 'users/ana/inbox/n1')));
  });

  it('otra cuenta no lee la bandeja ajena', async () => {
    await assertFails(getDocs(collection(beto(), 'users/ana/inbox')));
    await assertFails(getDoc(doc(beto(), 'users/ana/inbox/n1')));
  });
});

describe('Historial de envíos y dispositivos', () => {
  it('sólo el administrador lee notificaciones y resultados', async () => {
    await assertSucceeds(getDoc(doc(admin(), 'notifications/n1')));
    await assertSucceeds(getDocs(collection(admin(), 'notifications/n1/deliveries')));
    await assertFails(getDoc(doc(ana(), 'notifications/n1')));
    await assertFails(getDocs(collection(ana(), 'notifications/n1/deliveries')));
  });

  it('un claim admin que no es booleano no da acceso', async () => {
    const falso = env.authenticatedContext('ana', { admin: 'true' }).firestore();
    await assertFails(getDoc(doc(falso, 'notifications/n1')));
  });

  it('nadie escribe notificaciones desde el cliente, ni siquiera el administrador', async () => {
    await assertFails(setDoc(doc(admin(), 'notifications/n2'), { title: 'x' }));
    await assertFails(setDoc(doc(ana(), 'notifications/n2'), { title: 'x' }));
  });

  it('los tokens FCM no son accesibles desde el cliente', async () => {
    await assertFails(getDoc(doc(ana(), 'devices/d1')));
    await assertFails(getDoc(doc(admin(), 'devices/d1')));
    await assertFails(setDoc(doc(ana(), 'devices/d2'), { uid: 'ana', token: 'x' }));
  });
});

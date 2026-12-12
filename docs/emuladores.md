# Probar la app con los emuladores locales de Firebase

Gratis y sin tocar el proyecto real `jjp-julian-260913`: Auth, Firestore,
Functions y Storage corren en tu computador con el proyecto `demo-jjp-local`.
Las reglas de `firestore.rules` se aplican tal cual, así que también sirve
para probar reglas sin desplegarlas.

1. Compilar las Functions y arrancar los emuladores (déjalo abierto):

   ```bash
   npm --prefix functions run build
   firebase.cmd emulators:start --project demo-jjp-local --only auth,firestore,functions,storage
   ```

2. En otra terminal, sembrar cuentas y una obra de prueba:

   ```bash
   node emulator/seed.mjs
   ```

   Las cuentas (admin, gestor, supervisor, trabajador, cliente) y su
   contraseña están en `emulator/cuentas-emulador.json` (archivo local, no se
   sube a git; solo existen en el emulador).

3. Lanzar la app en el emulador de Android apuntando a los emuladores:

   ```bash
   flutter run --dart-define=USE_FIREBASE_EMULATORS=true
   ```

   Sin ese `--dart-define`, o en un APK release, la app usa Firebase real.
   Desde un teléfono físico, agrega
   `--dart-define=FIREBASE_EMULATOR_HOST=<IP de tu PC>`.

Los datos se borran al cerrar los emuladores. Push (FCM) y Crashlytics no
se emulan.

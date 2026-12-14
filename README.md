# app_asistencia

App Flutter del empleado: autentica contra el servidor y envía la asistencia a
la tablet cuya dirección recibe del QR.

## Configurar la sede

Al abrir la app, escanea el QR de configuración y confirma la URL de tu sede. Se admiten las direcciones HTTPS de controldeasistenciastec.com con la ruta /<sede>/web/api y la dirección local de pruebas http://192.168.1.16/horaexactaapp/web/api. La app guarda la selección y recupera la sesión si corresponde a la misma sede.

En el inicio de sesión, **Cambiar sede** vuelve a abrir el escáner. El cambio
se guarda al confirmar. El QR puede contener la URL sola o un objeto JSON como
`{"url":"https://controldeasistenciastec.com/ejemplo/web/api","name":"Sede Ejemplo"}`.
Cuando falta el nombre, se muestra el nombre conocido de la sede o el
identificador de la URL.

## Configurar el entorno de desarrollo

La compilación de Android y las pruebas se verificaron con **Flutter 3.50.1**
(que incluye **Dart 3.14.0**) y **JDK 21**.

1. Instala Flutter 3.50.1 y agrega su carpeta `bin` al `PATH`. Comprueba la
   versión con `flutter --version`.
2. Instala Android Studio. En **SDK Manager**, instala **Android SDK Platform 36**,
   **Android SDK Platform-Tools**, **Android SDK Command-line Tools** y
   **NDK (Side by side) 28.2.13676358**. Usa el JDK 21 de Android Studio.
3. Desde la raíz del repositorio, comprueba la instalación y ejecuta las pruebas:

   ```sh
   flutter doctor -v
   flutter doctor --android-licenses
   flutter pub get --enforce-lockfile
   flutter test
   ```

   Flutter genera `android/local.properties` con las rutas de los SDK de tu equipo.
   Ese archivo se mantiene local.

4. Para ejecutar la app, conecta un dispositivo Android con depuración USB o
   inicia un emulador. Comprueba que aparezca en `flutter devices` y ejecuta
   `flutter run`.

Para probar el flujo completo de asistencia, pide al equipo un QR de
configuración de sede, una cuenta de pruebas y acceso a una tablet de pruebas.
El dispositivo debe poder comunicarse con la tablet por la red local.

## Ejecutar y compilar para Android

Para compilar un APK de producción, crea `android/key.properties` con las
propiedades `storeFile`, `storePassword`, `keyAlias` y `keyPassword` de la clave
de firma. Si `storeFile` es una ruta relativa, se resuelve desde `android/app`.
Mantén `key.properties` y el almacén de claves fuera del repositorio.

Ejecuta estos comandos desde la raíz del proyecto con Flutter y el SDK de
Android instalados.

```powershell
flutter pub get
flutter run
flutter build apk --release
```

El APK se genera en `build/app/outputs/flutter-apk/app-release.apk`.

## Dirección de la tablet

El celular envía `employeeNumber` y `datetime` en JSON a
`http://<ip>:<puerto>/registrar`. El QR contiene `ip`, `puerto` (opcional,
predeterminado `8080`) y `ts` (milisegundos desde la época Unix).

En Android, se compara `ts` con la hora verificada del escaneo y se acepta
una diferencia de hasta un minuto. `datetime` usa esa misma hora en la zona
`America/Mexico_City`, con formato `yyyy/MM/dd HH:mm:ss`. La app sincroniza
la referencia por HTTPS y usa el tiempo transcurrido desde el arranque para
calcular la hora. Vuelve a consultar los servicios de hora después de un reinicio
o al cruzar las 04:00 de Ciudad de México. Si no hay una referencia vigente y
los servicios no responden, la app pide volver a escanear. Cuando la referencia
sigue vigente, puede registrar por la red local sin volver a consultar la hora.

La URL de la sede configura el inicio de sesión y la renovación de tokens.
La app restaura la sesión desde almacenamiento seguro y renueva el token si
vence en 30 segundos o menos. Ante un fallo de conexión, una espera agotada o
HTTP 5xx, usa el empleado de la sesión guardada para registrar por LAN. Si el
servidor rechaza la renovación con HTTP 401 o 403, pide iniciar sesión nuevamente.
Las sesiones anteriores que no incluían tokens requieren volver a iniciar sesión.

El teléfono debe poder alcanzar la tablet en la red local. Configura también
el generador de QR para enviar sus registros al mismo entorno de backend;
este parámetro de la app del empleado no cambia la configuración del generador.

El manifiesto principal de Android declara `INTERNET` y permite HTTP para el
servidor local y las IP variables de las tablets, también en release.
La preparación y los comandos de esta guía corresponden a Android.

Para probar en dispositivos: inicia sesión con un empleado de pruebas, escanea
un QR vigente y comprueba la recepción en la tablet y el backend de pruebas.

Referencia: [declaraciones de compilación de Dart y Flutter](https://dart.dev/libraries/core/environment-declarations).

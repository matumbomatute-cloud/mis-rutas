MIS RUTAS — PAQUETE PARA UN REPOSITORIO NUEVO
==============================================

Esta carpeta contiene el proyecto web y el proyecto Android de Mis Rutas.
La versión incluye bienvenida y acceso, perfil con foto, cambio/recuperación de
contraseña, cuatro mapas, rutas importadas en GPX/TCX, estadísticas, logros,
categorías personalizadas, perfiles sociales con privacidad y grupos de actividades.

CREAR UN REPOSITORIO NUEVO EN GITHUB
-----------------------------------
1. Descomprime este ZIP en una carpeta.
2. En GitHub pulsa el + de arriba a la derecha y elige New repository.
3. Pon un nombre, por ejemplo mis-rutas-pruebas, y déjalo vacío (sin README).
4. Pulsa Create repository. GitHub mostrará instrucciones para subir una carpeta.
   Para hacerlo sin comandos, entra en Add file > Upload files, arrastra los archivos
   descomprimidos (index.html, config.js, etc.) y pulsa Commit changes.
5. Para mostrarlo como web, abre Settings > Pages y configura Deploy from a branch,
   rama main y carpeta /(root). GitHub te enseñará la dirección pública.
6. Con la dirección de la web que te dio GitHub Pages, dile a Supabase que puede volver
   a esa dirección después de confirmar un correo o recuperar una contraseña:
   a. Abre Supabase e ingresa al proyecto que usa la app.
   b. En el menú de la izquierda entra en Authentication y luego en URL Configuration.
   c. Busca Redirect URLs, pulsa Add URL y pega la dirección completa de GitHub Pages.
      Tiene esta forma: https://TU-USUARIO.github.io/NOMBRE-DEL-REPOSITORIO/
      Sustituye las dos partes en mayúsculas por las tuyas y conserva la barra final.
   d. Pulsa Save changes.
   Si también quieres usar la recuperación de contraseña en el APK, repite Add URL con
   esta dirección exacta: misrutas://recovery

SUPABASE: ¿TENGO QUE CAMBIAR ALGO?
---------------------------------
El archivo config.js ya apunta al mismo proyecto de Supabase que usa la versión que
probaste. Para conservar esa cuenta y sus datos, no cambies config.js.

Para que funcionen las nuevas opciones sociales, actualiza las tablas de Supabase:
1. En el repositorio ya creado, sube/reemplaza los archivos nuevos de este ZIP, incluido
   supabase.sql. Si aún no creaste el repositorio, sube todos los archivos del ZIP.
2. En Supabase abre SQL Editor > New query.
3. Abre el archivo supabase.sql de este ZIP con un editor de texto, copia todo el contenido
   y pégalo en el cuadro de SQL Editor. Pulsa Run.
   Esto añade las tablas y reglas de la Comunidad. No elimina las rutas ya guardadas.
4. Recarga la página de la app. Cada persona debe iniciar sesión para usar la Comunidad.

Los perfiles y actividades empiezan como privados. Para salir en «Conocer gente», cada
persona tiene que hacer público su perfil y activar voluntariamente aparecer en búsquedas.
La búsqueda envía la ubicación actual a Supabase para calcular la distancia; no la muestra
a otras personas. La ubicación de búsqueda guardada en el perfil se redondea para que sea
aproximada. La distancia mostrada es orientativa.

Al crear un grupo, la app da un código de invitación. Comparte ese código solo con las personas
que quieres que entren. Dentro del grupo se pueden publicar avisos, quedadas con fecha y hora,
fotos y archivos GPX/TCX; los avisos aparecen a los demás miembros dentro de la app mientras
usan la Comunidad. No son notificaciones push al teléfono cuando la app está cerrada.

Solo crea otro proyecto Supabase si quieres que las pruebas estén completamente separadas,
con cuentas y datos distintos. Es opcional y lleva estos pasos:
1. En Supabase pulsa New project y crea un proyecto nuevo.
2. Dentro del proyecto nuevo abre SQL Editor, crea una consulta nueva, copia allí todo el
   contenido de supabase.sql que viene en este ZIP y pulsa Run.
3. Abre Project Settings > API. Copia Project URL y la clave Publishable.
4. Abre config.js con un editor de texto. Sustituye el valor de SUPABASE_URL por Project URL
   y el de SUPABASE_ANON_KEY por Publishable key. Guarda el archivo y vuelve a subirlo a
   GitHub para que la página use el proyecto nuevo.

La Publishable key puede estar en la web. Nunca uses aquí una clave llamada Secret o
service_role: esas claves dan acceso de administrador y deben mantenerse privadas.

CATEGORÍAS PERSONALIZADAS
-------------------------
En el menú lateral pulsa «+ Agregar nueva opción» y escribe, por ejemplo, Entreno,
Carrera o Natación. Las categorías quedan guardadas en el navegador del dispositivo.
También viajan dentro de Exportar copia/Restaurar copia.

APK PARA ANDROID
----------------
El archivo android-wrapper/Mis-Rutas-debug.apk se puede copiar al teléfono e instalar.
Android puede pedir permiso para instalar aplicaciones desde el navegador o desde
Archivos. Es una versión de depuración firmada para instalar manualmente, no para
publicar en Google Play. Necesita internet para mapas, inicio de sesión y sincronización.

El proyecto fuente y el script para reconstruirlo están en android-wrapper. En un Mac
con Android SDK instalado, abre Terminal en android-wrapper y ejecuta:
  ./build-apk.sh
El APK recompilado aparecerá como android-wrapper/Mis-Rutas-debug.apk.

DATOS
-----
Las rutas guardadas en modo invitado permanecen en el almacenamiento del navegador
del dispositivo. Inicia sesión para sincronizar con Supabase y usar la cuenta en otros
dispositivos. El APK almacena sus datos separados de Chrome y de la web.

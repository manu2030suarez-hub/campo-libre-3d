# Campo Libre 3D — versión nativa Godot

Esta carpeta inicia la reconstrucción nativa para Android con Godot 4. El proyecto Godot está en la raíz del repositorio (archivo `project.godot`) para poder importar directamente los modelos que ya existen en `assets/`.

## Estado actual
- Escena inicial 3D y luz ambiental.
- Suelo de prueba y árboles provisionales.
- Carga del primer personaje GLB disponible (criminal, chica o saku).
- Controlador CharacterBody3D con gravedad, salto, caminar y correr.
- Joystick táctil, botón de salto, botón de correr y gesto táctil para girar la cámara.

## Abrir
Abrir la raíz del repositorio como proyecto con Godot 4.3 o posterior. Elegir la escena principal automáticamente.

## Pendiente antes del APK
- Importar y revisar todos los GLB y sus animaciones.
- Sustituir el escenario provisional por el mapa real.
- Añadir armas, combate, interfaz, selección de personaje y multijugador.
- Configurar Android SDK, plantillas de exportación, identificador de paquete y firma.
- Exportar e instalar un APK de prueba en un dispositivo real.

Este prototipo todavía no es el juego completo ni un APK compilado.

<div align="center">

<img src="docs/assets/icon.png" width="128" alt="Icono de Almena: una almena con un cursor encendido">

# Almena

**Que diga «hecho» no lo demuestra.**

La terminal para Mac pensada para trabajar con agentes. Mira qué hacen, comprueba lo que han hecho y entérate cuando te necesiten.

[**Prueba la demostración en la web**](https://gtrujillov.github.io/almena/?lang=es)

[**Descargar para Mac**](https://github.com/gtrujillov/almena/releases/latest) · [English](README.md) · [Avisar de un problema](https://github.com/gtrujillov/almena/issues/new/choose)

Beta gratuita · macOS 14 o posterior · Apple silicon e Intel · 7 idiomas

<img src="docs/assets/workspace-es-dark.png" alt="Almena con dos agentes en espera, una terminal y la revisión de cambios">

<sub>Proyecto de demostración con sesiones de ejemplo.</sub>

</div>

## Por qué

Que un agente diga «hecho» no demuestra nada. Y con varios a la vez, uno puede llevar diez minutos parado esperando un permiso. Almena reúne todo el ciclo:

1. **Acuerda.** Pulsa `⌘N`, escribe la tarea y, si quieres, qué significa terminado: un comando como `npm test` o una frase. En un proyecto de Xcode, **Pruebas de Xcode** te escribe el comando, y Almena cuenta cuántas pruebas se han ejecutado de verdad. El agente puede trabajar en su propio worktree de Git.
2. **Entérate.** La luz se enciende cuando alguien te necesita. Primero van los permisos y las preguntas.
3. **Responde.** Pulsa `⌘J` para ir allí o contesta desde la bandeja con `⌘I`.
4. **Comprueba.** Cuando el agente termina, Almena ejecuta los comandos y te dice el resultado. Si cambia una sola línea de código, el resultado caduca.
5. **Revisa.** Pulsa `⌘R`. Primero ves lo que un «todo pasa» puede esconder: pruebas borradas, saltadas o que esperan otra cosa, comprobaciones que han cambiado y posibles claves. Cuenta desde que empezó la tarea, aunque el agente haga commit. Haz clic en una línea, coméntala y envía todos los comentarios al agente.
   Con Claude Code ves también el recorrido hasta la solución: qué buscó, leyó y cambió, y qué dijo antes. Escribe con tus palabras por qué es correcta: vuelve a aparecer cuando esos archivos cambien otra vez.
6. **Enséñalo.** Pulsa `⇧⌘C` y tendrás un informe con lo que conviene mirar, lo que ha pasado, lo que ha fallado y lo que no ha comprobado nadie. Pégalo en tu pull request.

Fija tus proyectos en la barra lateral y ponles nombre, color y emoji. Y si un límite de uso o un error para a un agente, lo sabes al momento.

La barra lateral enseña cuánto queda de tu plan de Claude Code y cuándo se renueva. Si el límite para una tarea, Almena puede continuarla a esa hora, solo si se lo pides. Una tarea en su propia copia lleva los archivos indicados en `.worktreeinclude`, como `.env`, y se prepara con tu comando.

¿Se ha torcido? `⌘Y` deja los archivos como estaban antes de cualquier mensaje.

<div align="center"><img src="docs/assets/welcome-es.jpg" width="720" alt="La bienvenida de Almena: puntos de luz construyen una almena con el cursor encendido"></div>

La primera vez que la abres, más de cien mil puntos de luz cuentan esta historia, y aprendes las teclas pulsándolas. Puedes volver a verla desde el menú Ayuda.

<div align="center"><img src="docs/assets/inbox-es-dark.png" width="720" alt="Bandeja con un agente que pide permiso"></div>

## Instalación

1. Descarga el `.dmg` desde [Releases](https://github.com/gtrujillov/almena/releases/latest) y arrastra Almena a Aplicaciones.
2. Ábrela. **La beta no está notarizada por Apple**, así que macOS la bloqueará la primera vez. Cierra ese aviso con **Aceptar**, no con *Trasladar a la Papelera*. Después ve a **Ajustes del Sistema → Privacidad y seguridad** y pulsa **Abrir igualmente**. Solo se hace una vez.

Cada versión incluye un archivo SHA-256 para comprobar la descarga. La bienvenida también verifica la firma de la app en tu Mac.

## Agentes

| Agente | Empezar con una tarea | Sabe cuándo te necesita | Reanudar |
| --- | --- | --- | --- |
| Claude Code | Sí | Permisos, preguntas y fin de turno | La misma conversación |
| Codex | Sí | Permisos, preguntas y fin de turno | Eliges en su lista |
| Gemini CLI, OpenCode, Cursor Agent, Copilot, Amp, Aider, Qwen Code y cualquier otro programa | Insertas el prompt con un clic | Cuando envía una notificación o toca la campana | — |

**Mira el flujo, no una lista de archivos.** Elige **Flujo** o pulsa `⇧⌘E`: Almena dibuja quién llama a lo que ha cambiado, desde la vista donde empieza, y qué es distinto entre antes y después. Una flecha de puntos es solo posible, no segura. De momento lee Swift. Pellizca o pulsa `⌘+` y `⌘−` para acercarlo o alejarlo, y elige una función para leer su código con los cambios. Se hace en tu Mac a partir del código, así que no gasta tokens.

**La terminal, más fácil de leer.** Almena muestra Claude Code como un registro claro con la tipografía de tu terminal: tus órdenes, lo que ejecuta y cada cambio como un diff. Pulsa `y` o `n` para los permisos, `↑` para tus órdenes anteriores y `⌃C` para parar. Debajo sigue la vista original: cambia con el selector **Almena / Terminal** o con `⌘E`, o déjala por defecto en Ajustes. También puedes elegir quién te acompaña mientras trabaja, desde unos puntos discretos hasta un kickflip. Almena la dibuja con lo que el agente ya comunica, así que no gasta tokens extra. Los demás agentes usan la vista original.

Los agentes usan tu cuenta y tu configuración. Almena les pasa sus ajustes al abrirlos y nunca modifica tus archivos.

## Teclado

| Acción | Teclas |
| --- | --- |
| Nueva tarea | `⌘N` |
| Bandeja | `⌘I` |
| Ir a quien te necesita | `⌘J` |
| Revisar cambios | `⌘R` |
| Comprobar el trabajo | `⌘U` |
| Informe de prueba para una pull request | `⇧⌘C` |
| Volver atrás en el tiempo | `⌘Y` |
| Cambiar la vista de la terminal | `⌘E` |
| Flujo del cambio | `⇧⌘E` |
| Acercar / alejar / ver entero el flujo | `⌘+ / ⌘− / ⌘0` |
| Buscar en la conversación | `⌘F` |
| Buscar o ejecutar | `⌘K` |
| Nueva terminal | `⌘T` |
| Dividir a la derecha / abajo | `⌘D / ⇧⌘D` |
| Panel siguiente / anterior | `⌘] / ⌘[` |
| Ir a la sesión | `⌘1–9` |
| Todos los atajos | `⌘/` |

Todos los atajos se pueden cambiar en Ajustes → Atajos.

## Privacidad y límites

Qué protege Almena, qué no y cómo avisar de un problema en privado: [SECURITY.md](SECURITY.md) (en inglés).

- Sin cuenta y sin analíticas. Una vez al día pregunta a GitHub si hay una versión nueva; puedes desactivarlo.
- Para dibujar el flujo, un programa aparte lee los archivos Swift del proyecto que Git no ignora. No tiene red y no puede escribir ni abrir nada más. El resultado se queda en memoria.
- Las sesiones, las notas y la distribución se guardan en tu Mac. Los procesos se detienen al salir; las conversaciones de Claude Code se reanudan.
- Los agentes se ejecutan con tus permisos y pueden leer archivos y enviar datos como siempre. Almena no los aísla.
- Lo que has revisado y lo que escribes sobre un cambio se quedan en tu Mac, en la carpeta de Almena. Ningún agente lo recibe. Se conservan al cerrar la sesión.
- El recorrido es lo que comunica el agente. Un comando puede leer otros archivos sin decirlo, y lo que dijo es su explicación, no una prueba.
- Las comprobaciones ejecutan los comandos que escribiste sobre el código del agente, con tus permisos, como si los teclearas tú. Puedes evitar que se ejecuten solas.
- Para volver atrás, Almena guarda copias de los archivos que Git no ignora, en su propia carpeta de tu Mac. Se borran al cerrar la sesión. Tus commits y tu index no cambian nunca.
- Que una comprobación pase solo significa eso. No dice que el código esté bien. Las alertas son reglas que leen el texto de tus archivos: enseñan qué ha cambiado, no por qué, y se les puede escapar algo.
- Los programas de la terminal no pueden leer ni cambiar tu portapapeles. Los enlaces piden confirmación si ocultan su dirección.
- Almena nunca hace commit, merge ni push. Solo quita un worktree si lo aceptas y todo está en commits.

## Compilar

Necesitas Xcode 26. Usa la 26.0.1 para empaquetar la app: el compilador de la 26.6 falla al optimizarla.

```sh
swift test
./scripts/package.sh            # dist/Almena.app para este Mac
./scripts/package.sh --release  # app universal y DMG
```

Para añadir un idioma o ayudar de otra forma, lee [CONTRIBUTING.md](CONTRIBUTING.md).

## Licencia

El código es público para que puedas leerlo, pero no es código abierto. Almena es gratis, también en el trabajo. No se puede vender ni distribuir, con cambios o sin ellos. Lee la [licencia](LICENSE), en inglés.

## Gracias

La terminal funciona con [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) y el flujo con [tree-sitter](https://github.com/tree-sitter/tree-sitter). Consulta los [avisos de terceros](THIRD_PARTY_NOTICES.md).

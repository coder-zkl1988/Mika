<!-- translated-from: README.md @ b01ffe2f1532 -->

<div align="center">

<img src="../media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**El asistente de IA que vive en tu móvil: dile una frase y lo deja hecho en segundo plano.**

Maneja apps, navega por la web, ejecuta código, crea imágenes y vídeos, contesta y hace llamadas, y lee y escribe los datos de tu móvil. Trabaja en una pantalla oculta en segundo plano, así que puedes seguir usando el móvil con normalidad.

<sub><a href="#empieza-en-tres-pasos">Empezar ↓</a> · <a href="../README.en.md">Documentación</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · Español · [Türkçe](README.tr.md) · [Tiếng Việt](README.vi.md) · [Português](README.pt.md) · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

<sub>Esta versión en español es una traducción del README en inglés. Si ves algo que suena raro o que no coincide con el original, te agradecemos que lo corrijas con un PR.</sub>

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>No te quita la pantalla</b><br/><sub>Trabaja en una pantalla aparte en segundo plano mientras usas el móvil</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Funciona con cualquier app</b><br/><sub>Lee la pantalla y encuentra los botones como una persona, sin integraciones por app</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Instalar y listo</b><br/><sub>Un solo APK: sin root y sin ordenador conectado todo el rato</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Chats locales y sincronizados</b><br/><sub>Elige qué chats anteriores sincronizar</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Mejora con el uso</b><br/><sub>Recuerda tus preferencias y convierte las tareas terminadas en habilidades</sub></td>
</tr>
</table>

## Qué puede hacer por ti

<p align="center">
  <img src="../media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="../media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Apps**: «Resume de qué se habló hoy en el grupo»; configura WanDot como asistente digital predeterminado y mantén pulsado el botón de encendido para llamarlo con la pantalla actual <sub>(funciona con cualquier app, sin root ni integraciones por app; inicios de sesión, códigos de verificación y pagos te los deja a ti)</sub>
- **Web**: «Mira qué opina la gente de estos auriculares y resume pros y contras», «Descarga el PDF de este artículo y tradúcelo al español» <sub>(un navegador integrado de tipo escritorio que mantiene la sesión, descarga y sube archivos)</sub>
- **Archivos**: «Transcribe esta grabación y conviértela en un acta de la reunión», «Junta en una sola hoja de Excel las tablas de estas capturas» <sub>(cada conversación tiene un sandbox de Linux que ejecuta Python, Node y shell)</sub>
- **Crear**: envías una foto, «cambia el fondo por una playa»; «haz un vídeo de 5 segundos con esta foto» <sub>(imágenes con OpenAI o Gemini, vídeos con Volcengine Ark Seedance o OpenAI, todo con tu propia clave)</sub>
- **Llamadas**: «Llama al técnico y pregúntale a qué hora puede venir mañana a arreglar el aire acondicionado»; después de una llamada, redacta un mensaje de seguimiento <sub>(modo Estándar: reconocimiento de voz → tu modelo de chat → síntesis de voz, con cualquier modelo; o Tiempo real con OpenAI Realtime, Volcengine Ark Doubao o Google Gemini Live)</sub>
- **Datos del móvil**: «Pasa la reunión de mañana a las 4 y avisa por SMS a todos los invitados», «¿Cuál era el código de verificación de hace un momento?», «Activa No molestar y desactívalo mañana a las 7»
- **Automatización**: «Haz mis check-ins diarios en estas apps de compras, y a partir de ahora cada día a las 8», «Avísame cuando esto baje más de 50 dólares»
- **Miniaplicaciones**: «Hazme un registro de cuánta agua bebo», «¿Cuánta agua he bebido esta semana?» <sub>(pequeñas herramientas que WanDot crea en el chat, cada una con sus propios datos y pantalla; las tareas programadas y los recordatorios también pueden anotar en ellas)</sub>

## Llámalo desde cualquier sitio

| Desde | Cómo |
|---|---|
| **Cápsula flotante** | En cualquier app, toca la cápsula y elige **Preguntar sobre esta pantalla** para enviarle lo que estás viendo: «¿qué le respondo?», «guarda estos sitios»; también puedes escribir o hablar |
| **Mantener pulsado el botón de encendido** | Con WanDot como asistente digital predeterminado, mantenlo pulsado para llamarlo con la pantalla actual adjunta |
| **Llamadas** | Contesta y hace llamadas por ti, y luego redacta un resumen y mensajes de seguimiento |
| **SoYoung Harness Desktop** | Vincula el teléfono en [Mis dispositivos](../device-link.md) por red local o con tu cuenta de empresa. Intercambia mensajes y, con permiso adicional, envía tareas y archivos. La pantalla solo se comparte en la red local. |

## Empieza en tres pasos

1. Instala el APK de WanDot proporcionado por tu organización.
2. **Conecta un modelo**: en Ajustes › Modelo, introduce una clave de API o simplemente inicia sesión con una cuenta de SoYoung Harness, ChatGPT, xAI u OpenRouter ([modelos e inicio de sesión](../models.en.md)). Los modelos se cobran a los precios del proveedor; WanDot en sí es gratis.
3. **Para que maneje apps del móvil**: sigue el asistente «Set up phone control» de los ajustes y empareja la depuración inalámbrica una sola vez ([guía de configuración](../setup-guide.en.md)). Si solo quieres chatear, navegar y trabajar con archivos, puedes saltarte este paso.

Después, prueba a decirle: «Pon alarmas mañana a las 9:40 y a las 10:00».

## Y más

- **Háblale mientras trabaja**: añade, corrige o detén la tarea en cualquier momento; después de pararla, di «sigue» y continúa donde lo dejó.
- **Tareas guardadas y de varios pasos**: guarda lo que dices a menudo como plantillas con huecos; encadena varios pasos y los hará en orden.
- **Mantén pulsado para hablar**: el reconocimiento de voz del propio móvil, más de una decena de proveedores de voz o un paquete de voz sin conexión.
- **Extensiones**: servidores MCP (Notion, GitHub y más, con configuración guiada) y plugins; un bot de Feishu ([Feishu](../feishu.en.md)).
- **Mira cada paso**: repasa qué tocó y qué escribió en cada paso; consumo de tokens por día y por proveedor.

Por defecto WanDot va en **modo autónomo** y lo hace todo sin más; si lo desactivas en Ajustes › Control del teléfono, te consulta antes de pagar, llamar o desinstalar y restablecer apps ([qué te pregunta WanDot antes](../modes.en.md)). Para los detalles de cada función, consulta las [funciones en detalle](../features.en.md).

<details>
<summary>Apps y sitios web con conocimiento de uso integrado (los que no aparecen también funcionan)</summary>

La lista completa está en la sección [And more](../../README.md#and-more) del README en inglés y se actualiza sola a medida que cambia el conocimiento integrado.

</details>

<details>
<summary>Proveedores de modelos compatibles</summary>

Los proveedores predefinidos y los tipos de API a los que se puede conectar con «Custom» aparecen en la sección [And more](../../README.md#and-more) del README en inglés, que se actualiza sola a partir del código.

También puedes prescindir de la clave e iniciar sesión con una cuenta de ChatGPT (Go / Plus / Pro / Business), xAI / Grok u OpenRouter. Los pasos para añadir un modelo y lo que conviene saber de cada inicio de sesión están en [modelos e inicio de sesión](../models.en.md).

</details>

## En qué móviles funciona

El chat, la web y los archivos funcionan desde Android 10; manejar apps requiere Android 12, y **se recomienda Android 14+**.

<details>
<summary>Requisitos detallados</summary>

| | Requisito |
|---|---|
| Chat, web, archivos | Android 10 o posterior |
| Manejar apps del móvil | Android 12 o posterior; **se recomienda Android 14+** (la pantalla en segundo plano tiene su propio foco, así que no interfiere cuando escribes en la pantalla principal, y las tareas de distintas conversaciones pueden ejecutarse a la vez) |
| Sandbox de Linux | Dispositivos arm64 |
| Llamadas con IA | Depende del audio de llamadas del móvil; en algunos modelos la otra persona no oye a la IA |

</details>

## Privacidad y seguridad

- El modelo elegido recibe tus solicitudes. SoYoung Harness sincroniza los chats de empresa nuevos y sus adjuntos originales. De los anteriores, solo sincroniza los que elijas. Las claves API se cifran en el teléfono. Eliminar la copia en la nube conserva los chats locales y los archivos guardados aparte.
- La memoria solo guarda las preferencias y formas de hacer las cosas que le has indicado claramente, y puedes verlas, editarlas o borrarlas; solo guarda contraseñas, códigos o números de tarjeta cuando le pides que los recuerde.
- Manejar automáticamente apps y sitios web de terceros puede ir en contra de sus condiciones de uso, así que decide tú. Para lo importante, revisa los resultados ([aviso legal](../disclaimer.en.md)). Apps como WeChat tienen sus propios controles de riesgo y pueden mostrar un aviso de seguridad o limitar el inicio de sesión cuando se manejan de forma automática: ve con calma y ten cuidado con las cuentas importantes.

<details>
<summary><b>Preguntas frecuentes</b></summary>

**¿La depuración inalámbrica se desactiva sola?** Android la desactiva al cambiar de Wi-Fi o al reiniciar. Si se lo permites, WanDot la vuelve a activar por su cuenta; si aun así no conecta, vuelve a «Set up phone control» y empareja de nuevo.

**¿No encuentras la depuración inalámbrica en tu móvil?** Algunos sistemas no la incluyen. En ese caso puedes iniciar el asistente del móvil desde un ordenador por USB; consulta la [guía de configuración](../setup-guide.en.md).

**¿Hay pantallas que no se pueden leer ni capturar?** Las pantallas de pago o de introducción de contraseñas bloquean las capturas, así que WanDot te pide que te encargues tú.

**¿Puedo usar un modelo que se ejecuta en mi propio ordenador?** Sí: elige «Custom» como proveedor e introduce su dirección en tu red local.

**¿La app está en español?** Sí. La interfaz está en español, inglés, árabe, persa, chino simplificado, chino tradicional, japonés, coreano, portugués, ruso, indonesio, turco y vietnamita, sigue el idioma del sistema y se puede cambiar en Ajustes › Idioma y apariencia. El conocimiento integrado sobre apps y sitios web está escrito en chino, pero eso no te limita: el modelo lo entiende sin problema y puedes hablarle a WanDot en español.

Hay más respuestas en las [preguntas frecuentes](../faq.en.md).

</details>

## Cómo funciona

El asistente del móvil se inicia mediante la depuración inalámbrica (se empareja una sola vez) y abre las apps en una pantalla virtual aparte; WanDot lee la estructura de la interfaz, mira una captura cuando eso no basta y decide qué tocar a continuación. El diseño completo está en las [notas de arquitectura](../dev/architecture.md).

<details>
<summary>Diagrama</summary>

```mermaid
flowchart LR
    you["Lo que dices"] --> mobile["WanDot<br/>(en tu móvil)"]
    mobile <--> model["El proveedor de modelos que elijas"]
    mobile --> screen["Pantalla en segundo plano<br/>asistente del móvil + accesibilidad"] --> apps["Apps del móvil"]
    mobile --> web["Navegador integrado"] --> sites["Sitios web"]
    mobile --> data["Datos del móvil<br/>SMS, calendario, contactos…"]
    mobile --> box["Sandbox de Linux"]
    mobile --> call["Llamadas<br/>voz en tiempo real"]
```

</details>

## Licencia

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [Componentes de terceros](../../licenses/THIRD_PARTY_NOTICES.md)

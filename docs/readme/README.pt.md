<!-- translated-from: README.md @ b01ffe2f1532 -->
<div align="center">

<img src="../media/logo.png" alt="WanDot" width="88" />

# WanDot

<sub>SoYoung Harness · Android</sub>

**O assistente de IA que mora no seu celular: diga uma frase e ele resolve tudo em segundo plano.**

Ele usa apps, navega na web, executa código, cria imagens e vídeos, atende e faz ligações, e lê e grava os dados do seu celular. Ele trabalha numa tela oculta em segundo plano, então você continua usando o celular normalmente.

<sub><a href="#comece-em-três-passos">Começar ↓</a> · <a href="../README.en.md">Documentação</a></sub>

[English](../../README.md) · [简体中文](README.zh-CN.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · [한국어](README.ko.md) · [Español](README.es.md) · [Türkçe](README.tr.md) · [Tiếng Việt](README.vi.md) · Português · [Русский](README.ru.md) · [Bahasa Indonesia](README.id.md) · [العربية](README.ar.md) · [فارسی](README.fa.md) · [ئۇيغۇرچە](README.ug.md) · [Uyghurche](README.ug-Latn.md)

<sub>Esta versão foi traduzida do README em inglês. Se algo soar estranho ou não bater com o original, PRs são bem-vindos.</sub>

</div>

<table>
<tr>
<td align="center" width="20%" valign="top">📱<br/><b>Não ocupa a sua tela</b><br/><sub>Trabalha numa tela separada em segundo plano enquanto você usa o celular</sub></td>
<td align="center" width="20%" valign="top">🧩<br/><b>Funciona com qualquer app</b><br/><sub>Lê a tela e encontra os botões como uma pessoa, sem integração específica para cada app</sub></td>
<td align="center" width="20%" valign="top">📲<br/><b>Instalou, usou</b><br/><sub>Um único APK: sem root, sem computador ligado o tempo todo</sub></td>
<td align="center" width="20%" valign="top">🔒<br/><b>Conversas locais e sincronizadas</b><br/><sub>Escolha quais conversas antigas sincronizar</sub></td>
<td align="center" width="20%" valign="top">🧠<br/><b>Melhora com o uso</b><br/><sub>Lembra das suas preferências e transforma tarefas concluídas em habilidades</sub></td>
</tr>
</table>

## O que ele pode fazer por você

<p align="center">
  <img src="../media/hiyoung.en.light.png" width="238" alt="WanDot" />
  <img src="../media/hiyoung.en.dark.png" width="238" alt="WanDot" />
</p>

- **Apps**: "Resuma o que o grupo conversou hoje"; defina o WanDot como assistente digital padrão e mantenha o botão liga/desliga pressionado para chamá-lo com a tela atual <sub>(funciona com qualquer app, sem root e sem integração específica para cada app; logins, códigos de verificação e pagamentos ficam com você)</sub>
- **Web**: "Veja o que as pessoas dizem sobre estes fones e resuma prós e contras", "Baixe o PDF deste artigo e traduza para o português" <sub>(um navegador embutido de nível desktop que continua conectado, faz downloads e uploads)</sub>
- **Arquivos**: "Transcreva esta gravação e transforme em ata de reunião", "Junte as tabelas destas capturas de tela em uma planilha do Excel" <sub>(cada conversa tem uma sandbox Linux que executa Python, Node e shell)</sub>
- **Criar**: envie uma foto, "troque o fundo por uma praia"; "faça um vídeo de 5 segundos com esta foto" <sub>(imagens com OpenAI ou Gemini, vídeos com Volcengine Ark Seedance ou OpenAI, tudo com a sua própria chave)</sub>
- **Ligações**: "Ligue para o técnico e pergunte a que horas ele pode vir consertar o ar-condicionado amanhã"; depois da ligação, rascunhe uma mensagem de acompanhamento <sub>(modo Padrão: reconhecimento de voz → seu modelo de chat → síntese de voz, com qualquer modelo; ou Tempo real com OpenAI Realtime, Volcengine Ark Doubao ou Google Gemini Live)</sub>
- **Dados do celular**: "Passe a reunião de amanhã para as 4 e mande SMS para todos os convidados", "Qual era aquele código de verificação de agora há pouco?", "Ative o Não perturbe e desative amanhã às 7"
- **Automação**: "Faça meus check-ins diários nestes apps de compras, e daqui pra frente todo dia às 8", "Me avise quando isto baixar mais de R$ 250"
- **Miniapps**: "Faça um registro de quanta água eu bebo", "Quanta água eu bebi esta semana?" <sub>(pequenas ferramentas que o WanDot cria no chat, cada uma com seus próprios dados e tela; tarefas agendadas e lembretes também podem registrar nelas)</sub>

## Chame de qualquer lugar

| De onde | Como |
|---|---|
| **Cápsula flutuante** | Em qualquer app, toque na cápsula e escolha **Perguntar sobre esta tela** para mandar o que você está vendo: "como devo responder?", "salve estes lugares"; também dá para digitar ou falar |
| **Segurar o botão liga/desliga** | Com o WanDot como assistente digital padrão, mantenha pressionado para chamá-lo já com a tela atual anexada |
| **Ligações** | Atende e faz ligações por você, depois escreve um resumo e mensagens de acompanhamento |
| **SoYoung Harness Desktop** | Em [Meus dispositivos](../device-link.md), emparelhe pela rede local ou pela conta corporativa. Troque mensagens e, com autorização adicional, envie tarefas e arquivos. A tela só pode ser compartilhada na rede local. |

## Comece em três passos

1. Instale o APK do WanDot fornecido pela sua organização.
2. **Conecte um modelo**: em Configurações › Modelo, informe uma chave de API, ou simplesmente entre com uma conta do SoYoung Harness, ChatGPT, xAI ou OpenRouter ([modelos e login](../models.en.md)). Os modelos são cobrados pelos preços do provedor; o WanDot em si é gratuito.
3. **Para usar os apps do celular**: siga o assistente "Configurar o controle do celular" em Configurações e pareie a depuração sem fio no celular uma única vez ([guia de configuração](../setup-guide.en.md)). Pule esta etapa se você só quer chat, web e arquivos.

Depois, experimente dizer: "Coloque alarmes para 9:40 e 10:00 amanhã de manhã".

## E tem mais

- **Converse enquanto ele trabalha**: acrescente, corrija ou interrompa a qualquer momento durante uma tarefa; depois de parar, diga "continue" e ele retoma de onde parou.
- **Tarefas salvas e de várias etapas**: salve o que você diz com frequência como modelos com lacunas; encadeie várias etapas e ele faz tudo em ordem.
- **Segure para falar**: o reconhecimento de voz do próprio celular, mais de uma dúzia de provedores de voz ou um pacote de voz offline.
- **Extensões**: servidores MCP (Notion, GitHub e outros, com configuração guiada) e plugins; um bot do Feishu ([Feishu](../feishu.en.md)).
- **Veja cada passo**: reveja o que ele tocou e digitou em cada etapa; uso de tokens por dia e por provedor.

Por padrão o WanDot fica no **modo autônomo** e faz tudo sozinho; desative-o em Configurações › Controle do celular e ele consulta você antes de pagar, ligar ou desinstalar e redefinir apps ([o que o WanDot pergunta antes](../modes.en.md)). Para os detalhes de cada recurso, veja [recursos em detalhe](../features.en.md).

<details>
<summary>Apps e sites com conhecimento de uso embutido (o que não está na lista também funciona)</summary>

A lista completa está na seção [And more](../../README.md#and-more) do README em inglês e se atualiza automaticamente sempre que o conhecimento embutido muda.

</details>

<details>
<summary>Provedores de modelo suportados</summary>

A lista completa de provedores predefinidos, e os tipos de API a que a opção "Personalizado" se conecta, está na seção [And more](../../README.md#and-more) do README em inglês e se atualiza automaticamente a partir do código.

Você também pode dispensar a chave e entrar com uma conta do ChatGPT (Go / Plus / Pro / Business), xAI / Grok ou OpenRouter. Os passos para adicionar um modelo, e o que saber sobre cada tipo de login, estão em [modelos e login](../models.en.md).

</details>

## Quais celulares

Chat, web e arquivos funcionam a partir do Android 10; usar apps exige Android 12, e o **Android 14+ é recomendado**.

<details>
<summary>Requisitos detalhados</summary>

| | Requisito |
|---|---|
| Chat, web, arquivos | Android 10 ou mais recente |
| Usar apps do celular | Android 12 ou mais recente; **Android 14+ recomendado** (a tela em segundo plano tem o próprio foco, então não atrapalha o que você digita na tela principal, e tarefas de conversas diferentes podem rodar ao mesmo tempo) |
| Sandbox Linux | Dispositivos arm64 |
| Chamadas com IA | Depende do áudio de chamada do celular; em alguns poucos modelos, o outro lado não ouve a IA |

</details>

## Privacidade e segurança

- O modelo escolhido recebe seus pedidos. O SoYoung Harness sincroniza novas conversas corporativas e anexos originais. Só sincroniza as antigas que você escolher. As chaves API ficam criptografadas no celular. Remover a cópia na nuvem preserva conversas locais e arquivos salvos separadamente.
- A memória guarda apenas preferências e jeitos de fazer as coisas que você deixou claros, e você pode ver, editar ou apagar tudo; senhas, códigos e números de cartão só são guardados quando você pede para lembrar.
- Operar apps e sites de terceiros automaticamente pode violar os termos de serviço deles, então use o bom senso. Para qualquer coisa importante, confira os resultados ([aviso legal](../disclaimer.en.md)). Apps como o WeChat têm seus próprios controles de risco e podem mostrar um alerta de segurança ou restringir o login quando operados automaticamente: mantenha um ritmo moderado e tenha cuidado com contas importantes.

<details>
<summary><b>Perguntas frequentes</b></summary>

**A depuração sem fio desligou sozinha?** O Android desliga quando você troca de Wi-Fi ou reinicia o celular. Com a sua permissão, o WanDot liga de novo sozinho; se mesmo assim não conectar, volte a "Configurar o controle do celular" e pareie novamente.

**Não acha a depuração sem fio no celular?** Alguns sistemas de celular não têm essa opção. Você pode iniciar o assistente do celular a partir de um computador via USB; veja o [guia de configuração](../setup-guide.en.md).

**Algumas telas não podem ser lidas ou capturadas?** Páginas como as de pagamento e de digitação de senha bloqueiam capturas de tela, então ali o WanDot pede para você assumir.

**Posso usar um modelo rodando no meu próprio computador?** Sim: escolha "Personalizado" como provedor e informe o endereço dele na sua rede local.

**O app está em português?** Sim. A interface vem em português, inglês, árabe, persa, chinês simplificado, chinês tradicional, japonês, coreano, espanhol, russo, indonésio, turco e vietnamita, acompanha o idioma do sistema e pode ser trocada em Configurações › Idioma e aparência. O conhecimento embutido sobre apps e sites está escrito em chinês, mas isso não limita você: o modelo entende tudo, e você pode falar com o WanDot em português.

Mais respostas no [FAQ](../faq.en.md).

</details>

## Como funciona

O assistente do celular é iniciado pela depuração sem fio (pareamento uma única vez) e abre os apps numa tela virtual separada; o WanDot lê a estrutura da interface, olha uma captura de tela quando isso não basta e decide onde tocar em seguida. O projeto completo está nas [notas de arquitetura](../dev/architecture.md).

<details>
<summary>Diagrama</summary>

```mermaid
flowchart LR
    you["O que você diz"] --> mobile["WanDot<br/>(no seu celular)"]
    mobile <--> model["Provedor de modelo que você escolher"]
    mobile --> screen["Tela em segundo plano<br/>assistente do celular + acessibilidade"] --> apps["Apps no celular"]
    mobile --> web["Navegador embutido"] --> sites["Sites"]
    mobile --> data["Dados do celular<br/>SMS, agenda, contatos…"]
    mobile --> box["Sandbox Linux"]
    mobile --> call["Ligações<br/>voz em tempo real"]
```
</details>

## Licença

[Apache-2.0](../../LICENSE) · [NOTICE](../../NOTICE) · [Componentes de terceiros](../../licenses/THIRD_PARTY_NOTICES.md)

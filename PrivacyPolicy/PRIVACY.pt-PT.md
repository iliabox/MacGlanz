# Privacidade: não recolhemos nada

O MacGlanz **não tem SDK de análise, nem telemetria, nem contas e não faz por si próprio chamadas de rede** nem na app nem na CLI. Funciona totalmente offline. Os resultados das verificações, o histórico e o registo de auditoria permanecem no seu Mac, na pasta Application Support do seu utilizador, e nunca são enviados para lado nenhum.

Os únicos pedidos de rede que o projeto faz são: a verificação opcional de atualizações —apenas quando você próprio a inicia, o MacGlanz apenas lê por HTTPS os feeds de atualização que as apps instaladas indicam no seu próprio Info.plist, e não descarrega nem instala nada— e — se o escolher — ligar o servidor local `macglanz-mcp` ao seu próprio assistente de IA na sua própria máquina. Nenhum dos dois carrega os seus ficheiros.

Este site não carrega rastreadores, tipos de letra nem scripts de terceiros.

Questões: glanz@aistra.dev — veja [o repositório](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov — [GPL-3.0-only](https://github.com/iliabox/MacGlanz/blob/main/LICENSE)

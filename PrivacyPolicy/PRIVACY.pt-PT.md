# Política de privacidade

Esta política aplica-se ao MacGlanz (transferência direta) e ao Glanz for Mac (edição da Mac App Store), de Ilia Bulychov.

## Não recolhemos nada

O MacGlanz **não tem análise, telemetria, contas nem publicidade** e **não faz ligações de rede**. Nada sobre si ou os seus ficheiros é enviado a nós ou a terceiros. Se ativou nas Definições do Sistema do macOS a partilha com programadores, a Apple pode entregar ao programador relatórios de falhas; quem os recolhe é a Apple, não a app.

## O que fica no seu Mac e durante quanto tempo

| O quê | Ficheiro ou pasta | Quanto tempo |
|---|---|---|
| Histórico de limpezas: caminhos, tamanhos e localização no Lixo, para anular | `history.json` | Até o apagar |
| Registo de atividade: análises, limpezas, anulações, alterações de definições e outras ações, com caminhos de ficheiros quando se aplica | `audit.jsonl` | 90 dias; as entradas mais antigas são removidas quando a app arranca |
| Instantâneos do disco após uma Smart Scan para o ecrã de alterações: caminhos e tamanhos de até 100 000 maiores ficheiros | `snapshots/` | Os 30 mais recentes e um por semana durante mais 12 semanas |
| Itens ignorados: os caminhos que excluiu | `ignore.json` | Até os remover nas Definições |
| Definições, como o idioma e o agendamento | preferências | Até as apagar |

## Glanz for Mac (edição da Mac App Store)

Tudo o que está acima fica no contentor da própria app: `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Application Support/dev.aistra.macglanz/`, e as definições em `~/Library/Containers/dev.aistra.macglanz.mas/Data/Library/Preferences/`.

A app só lê o seu contentor e as pastas que escolher. De cada pasta escolhida guarda o nome e um marcador com permissão de acesso (`folder-grants.json`), para a escolha se manter após reiniciar. Remova uma pasta em Definições → Pastas e o marcador é apagado.

Para apagar tudo: saia da app, mova-a para o Lixo e apague `~/Library/Containers/dev.aistra.macglanz.mas/` (no Finder: Ir → Ir para a pasta).

## MacGlanz (transferência direta)

Os ficheiros acima estão em `~/Library/Application Support/dev.aistra.macglanz/`, e as definições em `~/Library/Preferences/dev.aistra.macglanz.plist`.

| O quê | Ficheiro ou pasta | Quanto tempo |
|---|---|---|
| Relatórios de análise guardados pelo `macglanz-cli` e pelo `macglanz-mcp` | `reports/` | Até os apagar |
| Pedidos de assistentes de IA, as suas respostas e as políticas permitidas | `mcp-pending.json`, `mcp-decisions.json`, `agent-policies.json` | Um pedido até ser respondido ou substituído; as últimas 100 respostas; as políticas até as revogar |

O acesso total ao disco é opcional. Permite à app ler caches e registos, e pode desativá-lo em Definições do Sistema → Privacidade e segurança → Acesso total ao disco. O MacGlanz também lê os dados dos navegadores e a lista de permissões das apps no seu Mac para os mostrar; tudo fica no seu Mac.

### Para apagar tudo

1. Desative nas Definições o arranque do agente da barra de menus no início de sessão. Se criou um agendamento com a ferramenta de linha de comandos, execute `macglanz-cli schedule remove`.
2. Saia do MacGlanz e mova-o para o Lixo.
3. Apague a pasta `~/Library/Application Support/dev.aistra.macglanz/` e o ficheiro `~/Library/Preferences/dev.aistra.macglanz.plist`.
4. Remova o MacGlanz do acesso total ao disco nas Definições do Sistema.

## Fora da app

Os ficheiros movidos para o Lixo ficam lá até ser esvaziado. Os relatórios exportados ficam onde os guardou. As ligações para esta política, para o GitHub e, apenas na transferência direta, para o Buy Me a Coffee abrem no seu navegador quando clica; esses sites têm as suas próprias políticas de privacidade.

Perguntas: glanz@aistra.dev — [GitHub](https://github.com/iliabox/MacGlanz).

---

© 2026 Ilia Bulychov

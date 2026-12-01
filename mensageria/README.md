# Rota Vital · Mensageria com fila compatível com SQS

Atividade individual 2 (Mensageria), Infraestrutura de Software, ADS, CESAR School, 2026.2.

Um **produtor** publica 21 pedidos de guia de transporte (20 válidos e 1 inválido) numa fila. **Consumidores** retiram as mensagens, geram a guia e só então apagam a mensagem. A mensagem inválida falha e volta para a fila depois do *visibility timeout*.

**Caminho escolhido: A (ElasticMQ local)**, sem conta na AWS. Rodei no GitHub Codespaces, que já vem com Docker.

## Estrutura

```
mensageria/
  consumidor.py   # lê da fila, processa e só depois apaga (delete_message)
  produtor.py     # publica 20 pedidos válidos + 1 inválido
  roteiro.sh      # roda os passos e salva as saídas em evidencias/
  evidencias/     # saídas dos comandos e prints
```

## Como rodar

### Passo 1: instalar as ferramentas

Na própria máquina:

- [Docker Desktop](https://docs.docker.com/get-started/get-docker/) aberto (no Windows, exige a virtualização ligada no BIOS)
- [AWS CLI v2](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- Python 3.12 e a biblioteca boto3: `pip install boto3`
- No Windows: Git Bash ou WSL

Ou no **GitHub Codespaces** (o que eu usei): no repositório, clique em **Code > Codespaces > Create codespace on main** e, no terminal:

```bash
pip install boto3
curl -sSo /tmp/awscli.zip https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip
unzip -q /tmp/awscli.zip -d /tmp && sudo /tmp/aws/install
aws --version
```

Depois, entre na pasta:

```bash
cd mensageria
```

### Passo 2: subir a fila

Terminal 1 (deixar rodando):

```bash
docker run --rm -p 9324:9324 softwaremill/elasticmq-native
```

Terminal 2 (credenciais falsas: o ElasticMQ aceita qualquer valor, mas a CLI exige que existam):

```bash
export AWS_ACCESS_KEY_ID=x AWS_SECRET_ACCESS_KEY=x AWS_DEFAULT_REGION=us-east-1
aws sqs create-queue --queue-name guias --attributes VisibilityTimeout=15 \
  --endpoint-url http://localhost:9324
```

Ou: `./roteiro.sh fila` (sobe o ElasticMQ em segundo plano, cria a fila e salva os atributos em `evidencias/01-fila.txt`).

### Passos 3 e 4: consumidor e produtor

Os arquivos `consumidor.py` e `produtor.py` são o código do enunciado. Mudei só três detalhes:

- o endereço e o nome da fila podem vir das variáveis `ENDPOINT` e `FILA` (o padrão continua `http://localhost:9324` e `guias`);
- `flush=True` nos `print`, para a saída aparecer na hora quando vai para arquivo;
- comentários.

### Passo 5.1: um consumidor

```bash
# terminal 2
python3 consumidor.py
# terminal 3
python3 produtor.py
```

Esperado: as 20 guias geradas e a mensagem inválida reaparecendo a cada ~15 s, com `ApproximateReceiveCount` aumentando.

Ou: `./roteiro.sh um` (roda os dois, espera 50 s e salva em `evidencias/02-um-consumidor.txt`, com a hora de cada linha).

### Passo 5.2: dois consumidores

Pare o consumidor (Ctrl+C) e abra dois terminais com `python3 consumidor.py`. Cada um mostra o seu PID no começo da linha. Depois rode `python3 produtor.py` de novo.

Ou: `./roteiro.sh dois` (salva em `evidencias/03-consumidor-A.txt`, `03-consumidor-B.txt` e `03-resumo.txt`).

> O roteiro limpa a fila (`purge-queue`) antes de cada etapa, para a mensagem inválida da etapa anterior não se misturar.

### Opcional: fila de mensagens mortas (DLQ)

```bash
./roteiro.sh dlq
```

Cria a fila `guias-dlq` e configura na `guias` uma `RedrivePolicy` com `maxReceiveCount=3`. A mensagem inválida é tentada 3 vezes e, na 4ª recepção, vai para a DLQ em vez de voltar para o consumidor. Saídas em `evidencias/04-dlq-*.txt`.

Para parar tudo: `./roteiro.sh parar`.

## Resultados observados

Executado no GitHub Codespaces com ElasticMQ (`softwaremill/elasticmq-native`), AWS CLI 2.43 e boto3. Os horários das evidências estão em UTC (17:14 UTC = 14:14 em Brasília).

**Fila:** `guias` criada com `"VisibilityTimeout": "15"` (`evidencias/01-fila.txt`).

**Um consumidor (PID 3289):**

| Hora | O que aconteceu |
|---|---|
| 17:14:21 | produtor envia 21 mensagens; o consumidor gera as 20 guias (G-R-001 a G-R-020) |
| 17:14:21 | mensagem inválida falha: `ApproximateReceiveCount: 1` |
| 17:14:36 | volta e falha de novo: `2` |
| 17:14:51 | `3` |
| 17:15:06 | `4` |

A inválida reapareceu exatamente a cada 15 s, que é o visibility timeout da fila.

**Dois consumidores (PIDs 3805 e 3807):**

| Consumidor | Guias | Quais |
|---|---|---|
| A (3805) | 12 | 001, 003, 005, 007, 009, 011, 013, 014, 016, 017, 018, 020 |
| B (3807) | 8 | 002, 004, 006, 008, 010, 012, 015, 019 |

As 20 guias foram geradas uma única vez cada, todas no mesmo segundo (17:15:17). Os dois consumidores se alternaram nas primeiras mensagens e a divisão não ficou exatamente igual (12 e 8). A inválida voltou às 17:15:17, 17:15:32 e 17:15:47 (contagem 1, 2, 3).

**DLQ (opcional, `maxReceiveCount=3`):** a inválida foi recebida e falhou às 17:16:01, 17:16:16 e 17:16:31 (contagem 1, 2, 3). Na tentativa seguinte, o ElasticMQ moveu a mensagem para a `guias-dlq`, onde ela aparece com o body `{"hospital": "H-Recife"}` e `ApproximateReceiveCount: 4`. A fila `guias` ficou vazia (`ApproximateNumberOfMessages: 0` e `NotVisible: 0`).

Print do resumo: [`evidencias/resumo-execucao.jpg`](evidencias/resumo-execucao.jpg).

## Respostas

> ✏️ Rascunho com as palavras da IA, para comparar com as suas. Substitua pelas suas respostas.

**1. Por que o consumidor só apaga a mensagem depois de processar? O que aconteceria se apagasse antes?**

Receber uma mensagem não tira ela da fila: só a esconde dos outros consumidores durante o *visibility timeout*. Ela só sai de verdade com o `delete_message`, que funciona como uma confirmação de "terminei". Apagando depois de processar, se o consumidor cair ou der erro no meio (como na mensagem inválida), a mensagem não é perdida: volta a ficar visível e outro consumidor tenta de novo. Se apagasse antes, qualquer falha no processamento faria o pedido sumir sem a guia ser gerada, e ninguém ficaria sabendo. No Rota Vital, isso seria uma bolsa de sangue sem guia de transporte.

**2. Com dois consumidores, como as mensagens se dividiram? A ordem foi mantida? O que a documentação do SQS diz sobre ordem nas filas padrão?**

Dividiram-se entre os dois: o consumidor A (PID 3805) gerou 12 guias e o B (PID 3807) gerou 8. Cada mensagem foi processada por um só consumidor, sem repetição. A ordem global não foi mantida: os pedidos se intercalaram entre os dois (A pegou 001, 003, 005..., B pegou 002, 004, 006...) e saíram praticamente juntos, então não existe "a ordem" do processamento como um todo.

A documentação do SQS diz que a fila padrão tem ordenação de melhor esforço (*best-effort ordering*): normalmente as mensagens saem na ordem em que entraram, mas isso não é garantido, e podem chegar fora de ordem ou mais de uma vez. Quem precisa de ordem estrita deve usar uma fila FIFO, que garante a ordem dentro de um mesmo grupo de mensagens (`MessageGroupId`) e entrega exatamente uma vez.

**3. A fila padrão garante entrega pelo menos uma vez, e a mesma mensagem pode chegar duas vezes. O que isso exige do consumidor? Como vocês o tornariam idempotente?**

Exige que processar a mesma mensagem duas vezes tenha o mesmo efeito que processar uma vez (idempotência). Senão, a mesma requisição poderia gerar duas guias. Para isso, eu usaria o `requisicaoId` como chave: antes de gerar a guia, o consumidor verifica numa tabela (por exemplo, DynamoDB ou uma tabela no banco com chave única) se aquela requisição já foi processada. Se já foi, só apaga a mensagem e segue. A gravação deve ser atômica, como um `INSERT` com restrição de unicidade ou um `PutItem` com condição de "não existe", para dois consumidores não passarem pela checagem ao mesmo tempo. Como o ID da guia é derivado do ID da requisição (`G-` + `requisicaoId`), repetir a operação também não cria uma guia diferente.

**4. Expliquem o visibility timeout com o que viram na mensagem inválida. Para que serve uma DLQ?**

Quando o consumidor recebe uma mensagem, ela não sai da fila: fica invisível para os outros consumidores pelo tempo do visibility timeout (15 s, nesta fila). Se o consumidor apaga a mensagem nesse intervalo, ela sai. Se não apaga, como na mensagem inválida (o `processar` lança erro e o `delete_message` não é chamado), ela volta a ficar visível quando o tempo acaba e é entregue de novo. Foi o que apareceu nos testes: a inválida voltou às 17:14:21, 17:14:36, 17:14:51 e 17:15:06, de 15 em 15 s, com o `ApproximateReceiveCount` subindo (1, 2, 3, 4).

O problema é que uma mensagem que nunca vai dar certo ficaria voltando para sempre, gastando processamento e poluindo os logs. A DLQ (fila de mensagens mortas) resolve isso: com `maxReceiveCount=3`, depois de 3 recebimentos sem sucesso o SQS move a mensagem para outra fila. No teste opcional, depois das tentativas das 17:16:01, 17:16:16 e 17:16:31, a mensagem foi parar na `guias-dlq` e a fila principal ficou vazia. Lá ela fica guardada para alguém analisar, corrigir e reenviar, e dá para criar um alarme quando a DLQ recebe mensagens.

**5. No Rota Vital, qual a diferença entre o hospital chamar a emissão de guia diretamente (síncrono) e passar por uma fila (assíncrono)? O que se ganha e o que se perde?**

No modo síncrono, o hospital chama o serviço de guias e espera a resposta. Se o serviço estiver fora do ar ou lento, o pedido falha ou trava, e o hospital precisa tentar de novo. Os dois lados ficam acoplados: precisam estar no ar ao mesmo tempo. No assíncrono, o hospital só publica o pedido na fila e recebe a confirmação de que a fila aceitou.

O que se ganha com a fila:
- desacoplamento: o serviço de guias pode cair ou ser atualizado sem perder pedidos, porque eles esperam na fila;
- absorção de picos: se vários hospitais pedem ao mesmo tempo, a fila segura e os consumidores processam no ritmo deles;
- escala horizontal: basta subir mais consumidores, como no Passo 5.2;
- novas tentativas automáticas e DLQ para os casos que falham sempre.

O que se perde:
- resposta imediata: o hospital não recebe a guia na hora e precisa de outro jeito de saber o resultado (consulta de status, notificação ou webhook);
- ordem garantida, na fila padrão;
- simplicidade: é mais uma peça para operar e monitorar, e o consumidor precisa ser idempotente.

Para um pedido urgente de sangue, dá para combinar os dois: o hospital recebe na hora um "pedido registrado" com o ID, e a guia é emitida de forma assíncrona logo em seguida.

## Evidências

Pasta [`evidencias/`](evidencias/):

| Arquivo | Conteúdo |
|---|---|
| `01-fila.txt` | ElasticMQ no ar e fila `guias` criada com `VisibilityTimeout=15` |
| `02-produtor.txt` / `02-um-consumidor.txt` | um consumidor: 20 guias e a inválida voltando a cada 15 s |
| `03-consumidor-A.txt` / `03-consumidor-B.txt` / `03-resumo.txt` | dois consumidores dividindo as mensagens |
| `04-dlq-config.txt` / `04-dlq-consumidor.txt` / `04-dlq-resultado.txt` | opcional: DLQ com `maxReceiveCount=3` |
| `resumo-execucao.jpg` | print com o resumo das três execuções |

Vídeo (até 3 min): ⟨link⟩

## Uso de IA

Conforme PO-CESAR-021.

- **Ferramenta:** Claude (Anthropic).
- **Finalidade:** organizar o código do enunciado no repositório, escrever o `roteiro.sh` (que registra a hora de cada linha e limpa a fila entre as etapas), configurar a DLQ opcional, executar os passos no GitHub Codespaces e rascunhar o README e as respostas.
- **Como validei:** ⟨descreva o que você conferiu⟩

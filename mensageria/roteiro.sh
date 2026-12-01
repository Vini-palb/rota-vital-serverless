#!/usr/bin/env bash
# Roda os passos da Atividade 2 e salva as saídas em evidencias/.
# Uso (de dentro da pasta mensageria/, com Docker aberto):
#   ./roteiro.sh fila     # Passo 2: sobe o ElasticMQ e cria a fila "guias" (VisibilityTimeout=15)
#   ./roteiro.sh um       # Passo 5.1: um consumidor + produtor (~50 s, para ver a inválida voltar)
#   ./roteiro.sh dois     # Passo 5.2: dois consumidores + produtor
#   ./roteiro.sh dlq      # Opcional: DLQ com maxReceiveCount=3
#   ./roteiro.sh parar    # para o ElasticMQ
set -u
cd "$(dirname "$0")"
mkdir -p evidencias
export AWS_ACCESS_KEY_ID=x AWS_SECRET_ACCESS_KEY=x AWS_DEFAULT_REGION=us-east-1
EP="--endpoint-url http://localhost:9324"
url_de() { aws sqs get-queue-url --queue-name "$1" --query QueueUrl --output text $EP; }

# prefixa cada linha com a hora (para ver o intervalo de 15 s)
hora() { while IFS= read -r l; do echo "$(date +%T) $l"; done; }

# limpa a fila (o SQS só permite um purge por fila a cada 60 s)
purgar() {
  aws sqs purge-queue --queue-url "$1" $EP 2>/dev/null || {
    echo "aguardando 60 s para poder limpar a fila..."; sleep 60
    aws sqs purge-queue --queue-url "$1" $EP; }
  sleep 1
}

consumidor() { python3 -u consumidor.py 2>&1 | hora > "$1" & }

case "${1:-}" in
  fila)
    docker rm -f elasticmq >/dev/null 2>&1
    docker run -d --rm --name elasticmq -p 9324:9324 softwaremill/elasticmq-native
    sleep 3
    {
      echo "\$ docker ps"; docker ps --filter name=elasticmq
      echo; echo "\$ aws sqs create-queue --queue-name guias --attributes VisibilityTimeout=15"
      aws sqs create-queue --queue-name guias --attributes VisibilityTimeout=15 $EP
      echo; echo "\$ aws sqs get-queue-attributes --attribute-names All"
      aws sqs get-queue-attributes --queue-url "$(url_de guias)" --attribute-names All $EP
    } 2>&1 | tee evidencias/01-fila.txt
    ;;
  um)
    URL=$(url_de guias)
    purgar "$URL"
    consumidor evidencias/02-um-consumidor.txt
    sleep 2
    python3 produtor.py | hora | tee evidencias/02-produtor.txt
    echo "aguardando 50 s para ver a mensagem inválida voltar..."
    sleep 50
    pkill -f consumidor.py; sleep 1
    cat evidencias/02-um-consumidor.txt
    echo; echo "guias geradas: $(grep -c 'guia G-' evidencias/02-um-consumidor.txt)"
    ;;
  dois)
    URL=$(url_de guias)
    purgar "$URL"
    consumidor evidencias/03-consumidor-A.txt
    consumidor evidencias/03-consumidor-B.txt
    sleep 2
    python3 produtor.py | hora | tee evidencias/03-produtor.txt
    sleep 35
    pkill -f consumidor.py; sleep 1
    for c in A B; do
      echo "== consumidor $c"; cat evidencias/03-consumidor-$c.txt
      echo "-> guias: $(grep -c 'guia G-' evidencias/03-consumidor-$c.txt)"; echo
    done | tee evidencias/03-resumo.txt
    ;;
  dlq)
    URL=$(url_de guias)
    aws sqs create-queue --queue-name guias-dlq $EP > evidencias/04-dlq-config.txt
    DLQ=$(url_de guias-dlq)
    {
      cat evidencias/04-dlq-config.txt
      ARN=$(aws sqs get-queue-attributes --queue-url "$DLQ" \
            --attribute-names QueueArn --query Attributes.QueueArn --output text $EP)
      echo "ARN da DLQ: $ARN"
      aws sqs set-queue-attributes --queue-url "$URL" $EP --attributes \
        "{\"RedrivePolicy\":\"{\\\"deadLetterTargetArn\\\":\\\"$ARN\\\",\\\"maxReceiveCount\\\":\\\"3\\\"}\"}"
      aws sqs get-queue-attributes --queue-url "$URL" --attribute-names RedrivePolicy $EP
    } 2>&1 | tee evidencias/04-dlq-config.txt
    purgar "$URL"
    consumidor evidencias/04-dlq-consumidor.txt
    sleep 2
    python3 produtor.py | hora
    echo "aguardando 60 s (3 tentativas de 15 s)..."
    sleep 60
    pkill -f consumidor.py; sleep 1
    {
      cat evidencias/04-dlq-consumidor.txt
      echo; echo "\$ mensagens na DLQ:"
      aws sqs receive-message --queue-url "$DLQ" \
        --attribute-names All --message-attribute-names All $EP
      echo; echo "\$ atributos da fila guias (deve estar vazia):"
      aws sqs get-queue-attributes --queue-url "$URL" \
        --attribute-names ApproximateNumberOfMessages ApproximateNumberOfMessagesNotVisible $EP
    } 2>&1 | tee evidencias/04-dlq-resultado.txt
    ;;
  parar)
    pkill -f consumidor.py; docker stop elasticmq
    ;;
  *)
    echo "uso: $0 fila | um | dois | dlq | parar"; exit 1 ;;
esac

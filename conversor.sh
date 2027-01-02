#!/bin/bash

PIPER_MODELS_DIR="${HOME}/.local/share/piper"
# A voz LibriTTS reúne 904 locutores, numerados de 0 a 903
LOCUTOR_EN="${CONVERSOR_LOCUTOR_EN:-0}"
# Usados por --minha-voz: gravação de referência e pasta do modelo XTTS
AMOSTRA_VOZ="${CONVERSOR_AMOSTRA_VOZ:-${HOME}/minha_voz.wav}"
DIR_XTTS="${CONVERSOR_DIR_XTTS:-${HOME}/xtts/modelos}"
LOG_FILE="/tmp/conversor_$(date +%s).log"
RAIZ_PROJETO="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
DIR_ARTEFATOS="${RAIZ_PROJETO}/storage/artifacts"
source "$RAIZ_PROJETO/audio_comum.sh"


normalizar_tabelas() {
  local arquivo="$1"
  local arquivo_tmp="${arquivo}.tables.tmp"

  awk '
    function trim(value) {
      gsub(/^[ \t]+|[ \t]+$/, "", value)
      return value
    }
    function parse_row(line, cells, count) {
      sub(/^[ \t]*\|/, "", line)
      sub(/\|[ \t]*$/, "", line)
      count = split(line, cells, /\|/)
      for (i = 1; i <= count; i++) cells[i] = trim(cells[i])
      return count
    }
    function is_separator(cells, count, i, cell) {
      if (count == 0) return 0
      for (i = 1; i <= count; i++) {
        cell = cells[i]
        gsub(/:/, "", cell)
        if (length(cell) < 3 || cell !~ /^-+$/) return 0
      }
      return 1
    }
    function write_row(cells, count, use_headers, i, text, part) {
      text = ""
      for (i = 1; i <= count; i++) {
        if (cells[i] == "") continue
        if (use_headers && i <= header_count && headers[i] != "") {
          part = headers[i] ": " cells[i]
        } else {
          part = cells[i]
        }
        text = text (text == "" ? "" : "; ") part
      }
      if (text != "") {
        if (text !~ /[.!?]$/) text = text "."
        print text
      }
    }
    function copy_cells(source, destination, count, i) {
      for (i = 1; i <= count; i++) destination[i] = source[i]
    }
    /^[ \t]*\|.*\|[ \t]*$/ {
      row_count = parse_row($0, row)
      if (is_separator(row, row_count)) {
        if (pending_count > 0) {
          header_count = pending_count
          copy_cells(pending, headers, header_count)
          pending_count = 0
          in_table = 1
        }
        next
      }
      if (in_table) {
        write_row(row, row_count, 1)
        next
      }
      if (pending_count > 0) write_row(pending, pending_count, 0)
      pending_count = row_count
      copy_cells(row, pending, pending_count)
      next
    }
    {
      if (pending_count > 0) {
        write_row(pending, pending_count, 0)
        pending_count = 0
      }
      print
      in_table = 0
      header_count = 0
    }
    END {
      if (pending_count > 0) write_row(pending, pending_count, 0)
    }
  ' "$arquivo" > "$arquivo_tmp" && mv "$arquivo_tmp" "$arquivo"
}

pos_processamento() {
  local arquivo="$1"
  local idioma="$2"
  local juntar_linhas="${3:-true}"
  local texto_graus=" graus Celsius"
  local texto_vezes="vezes"

  if [ "$idioma" = "EN" ]; then
    texto_graus=" degrees Celsius"
    texto_vezes="times"
  fi

  DEGREE_TEXT="$texto_graus" MULTIPLY_TEXT="$texto_vezes" \
    perl -CSD -Mutf8 -i -pe '
      s/\r//g;
      s/°C\b/$ENV{DEGREE_TEXT}/g;
      s/×/ $ENV{MULTIPLY_TEXT} /g;
      s/\s*[—–]\s*/, /g;
      s/[«»“”„"]//g;
      s/[✓✗→←↑↓•†‡¶™®↩│]/ /g;
      s/_{5,}|\*+|\^\d+//g;
      s/^[ \t]*(Continue reading|Ready for more\?|No posts\.|Get the app)[ \t.]*$//i;
      s/[ \t]+/ /g;
    ' "$arquivo"

  normalizar_tabelas "$arquivo"

  if [ "$juntar_linhas" = "true" ]; then
    perl -CSD -00 -i -ne \
      's/\s*\n\s*/ /g; s/^ +| +$//g; print "$_\n\n" if /[\p{L}\p{N}]/' \
      "$arquivo"
  fi
}

if [ -z "$1" ]; then
  echo "Uso: $0 <URL|ARQUIVO> [EN|BR] [--minha-voz|--piper] [--texto] [--debug]"
  echo ""
  echo "  URL      -> Endereço HTTP/HTTPS para baixar e processar"
  echo "  ARQUIVO  -> Caminho para arquivo de texto local"
  echo ""
  echo "  EN  ->  en_US-libritts-high (locutor: CONVERSOR_LOCUTOR_EN, 0 a 903)"
  echo "  BR  ->  a sua voz clonada (padrão); com --piper, pt_BR-cadu-medium"
  echo "  --minha-voz -> usa a sua voz clonada também em EN"
  echo "  --piper -> usa a voz do Piper no lugar da sua, bem mais rápida"
  echo "  --texto -> salva o texto processado sem gerar áudio"
  echo "  --debug -> exibe os detalhes completos dos erros no terminal"
  exit 1
fi

INPUT="$1"
TIMESTAMP=$(date +%s)
DEBUG_MODE=false
PIPER_LANGUAGE="BR"
TEXT_ONLY=false
MINHA_VOZ=auto

for argument in "${@:2}"; do
  case "${argument^^}" in
    --DEBUG) DEBUG_MODE=true ;;
    --DIALOGO) echo "Erro: --dialogo foi separado; use ./dialogar.sh com o roteiro A:/B:" >&2; exit 1 ;;
    --MINHA-VOZ) MINHA_VOZ=true ;;
    --PIPER) MINHA_VOZ=false ;;
    --TEXTO) TEXT_ONLY=true ;;
    EN|BR) PIPER_LANGUAGE="${argument^^}" ;;
  esac
done

if [ "$MINHA_VOZ" = auto ]; then
  if [ "$PIPER_LANGUAGE" = "BR" ]; then MINHA_VOZ=true; else MINHA_VOZ=false; fi
fi

if [ "$PIPER_LANGUAGE" = "EN" ] && ! [[ "$LOCUTOR_EN" =~ ^(0|[1-9][0-9]?|[1-8][0-9]{2}|90[0-3])$ ]]; then
  echo "Erro: CONVERSOR_LOCUTOR_EN deve ser um número de 0 a 903"
  exit 1
fi

# Detectar se é arquivo local ou URL
if [ -f "$INPUT" ]; then
  # É um arquivo local
  INPUT_TYPE="FILE"
  DOMAIN=$(basename "$INPUT" | sed 's/\.[^.]*$//')
else
  # Trata como URL
  INPUT_TYPE="URL"
  DOMAIN=$(echo "$INPUT" | awk -F/ '{print $3}')
fi

if [ "$INPUT_TYPE" = "URL" ] && ! command -v trafilatura >/dev/null 2>&1; then
  echo "Erro: trafilatura não encontrado. Instale com: pipx install trafilatura"
  exit 1
fi

TMP_HTML="/tmp/page_$TIMESTAMP.html"
case "$PIPER_LANGUAGE" in
  EN)
    PIPER_MODEL_NAME="en_US-libritts-high"
    ;;
  BR|*)
    PIPER_MODEL_NAME="pt_BR-cadu-medium"
    ;;
esac
PIPER_MODEL="${PIPER_MODELS_DIR}/${PIPER_MODEL_NAME}.onnx"

if [ "$MINHA_VOZ" = true ] && [ "$TEXT_ONLY" != true ]; then
  validar_minha_voz || exit 1
  PIPER_MODEL="$AMOSTRA_VOZ"
fi

if [ "$TEXT_ONLY" != true ] && [ ! -f "$PIPER_MODEL" ]; then
  echo "Erro: modelo '$PIPER_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR"
  exit 1
fi

if [ "$TEXT_ONLY" != true ]; then
  if [ "$MINHA_VOZ" != true ]; then
    validar_voz "$PIPER_MODEL" || exit 1
  fi
fi

if ! preparar_geracao; then
  log "ERRO: não foi possível criar a pasta da geração em $DIR_ARTEFATOS"
  exit 1
fi
trap limpar_geracao_vazia EXIT
OUTPUT_TEXT="${DIR_GERACAO}/text/${DOMAIN}_$TIMESTAMP.txt"
OUTPUT_AUDIO="${DIR_GERACAO}/audio/${DOMAIN}_$TIMESTAMP.wav"

if [ "$INPUT_TYPE" = "FILE" ]; then
  echo "Lendo arquivo local..."
  if [ ! -s "$INPUT" ]; then
    log "ERRO: arquivo não encontrado ou vazio: $INPUT"
    exit 1
  fi
  # Copia o arquivo como texto de entrada
  cp "$INPUT" "$OUTPUT_TEXT"
else
  echo "Baixando conteúdo da URL..."
  if ! curl -sfL "$INPUT" -o "$TMP_HTML"; then
    log "ERRO: falha ao baixar conteúdo da URL"
    rm -f "$TMP_HTML"
    exit 1
  fi

  if [ "$PIPER_LANGUAGE" = "EN" ]; then
    CODE_NOTICE="Code snippet omitted."
  else
    CODE_NOTICE="Trecho de c&oacute;digo omitido."
  fi
  perl -0pi -e 's|<pre\b.*?</pre>|<p>'"$CODE_NOTICE"'</p>|gis' "$TMP_HTML"

  echo "Extraindo texto do HTML..."
  trafilatura < "$TMP_HTML" > "$OUTPUT_TEXT"
fi

if [ ! -s "$OUTPUT_TEXT" ]; then
  log "ERRO: falha ao processar o arquivo/HTML"
  exit 1
fi

if ! converter_para_utf8 "$OUTPUT_TEXT"; then
  exit 1
fi

log "Texto salvo em: $OUTPUT_TEXT"

# Limpar arquivo HTML temporário se foi criado
if [ "$INPUT_TYPE" = "URL" ] && [ -f "$TMP_HTML" ]; then
  rm -f "$TMP_HTML"
fi

log "Pós-processando texto..."
if [ "$INPUT_TYPE" = "URL" ]; then
  pos_processamento "$OUTPUT_TEXT" "$PIPER_LANGUAGE" false
else
  pos_processamento "$OUTPUT_TEXT" "$PIPER_LANGUAGE" true
fi
log "Pós-processamento concluído."

if [ ! -s "$OUTPUT_TEXT" ]; then
  log "ERRO: nenhum texto permaneceu após o pós-processamento"
  exit 1
fi

if [ "$TEXT_ONLY" = true ]; then
  log "Processo concluído (somente texto)."
  log "Arquivo de texto: $OUTPUT_TEXT"
  exit 0
fi

TRECHO_DIR=$(mktemp -d)
TEXT_FILES=()
MODELS_FOR_TEXT=()
PAUSA_ENTRE_SEGMENTOS=false
TRECHO_PARAGRAPH_LINES=false
if [ "$INPUT_TYPE" = "URL" ]; then
  TRECHO_PARAGRAPH_LINES=true
fi
awk -v paragraph_lines="$TRECHO_PARAGRAPH_LINES" -v output_dir="$TRECHO_DIR" -v max_bytes=5000 '
  function write_paragraph(text, paragraph_bytes, filename) {
    if (text == "") return
    paragraph_bytes = length(text)
    if (trecho_bytes > 0 && trecho_bytes + paragraph_bytes > max_bytes) {
      trecho_number++
      trecho_bytes = 0
    }
    filename = sprintf("%s/trecho_%04d", output_dir, trecho_number)
    print text >> filename
    print "" >> filename
    trecho_bytes += paragraph_bytes
  }
  BEGIN { trecho_number = 1; trecho_bytes = 0 }
  paragraph_lines == "true" {
    if ($0 !~ /^[[:space:]]*$/) write_paragraph($0)
    next
  }
  /^[[:space:]]*$/ {
    write_paragraph(paragraph)
    paragraph = ""
    next
  }
  {
    paragraph = paragraph ? paragraph " " $0 : $0
  }
  END { write_paragraph(paragraph) }
' "$OUTPUT_TEXT"

TRECHO_FILES=("${TRECHO_DIR}"/trecho_*)
if [ ! -f "${TRECHO_FILES[0]}" ]; then
  log "ERRO: não foi possível dividir o texto em parágrafos"
  rm -rf "$TRECHO_DIR"
  exit 1
fi
TEXT_FILES=("${TRECHO_FILES[@]}")
for trecho in "${TEXT_FILES[@]}"; do
  MODELS_FOR_TEXT+=("$PIPER_MODEL")
done

renderizar_audio
log "Arquivo de texto: $OUTPUT_TEXT"

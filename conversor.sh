#!/bin/bash

PIPER_MODELS_DIR="${HOME}/.local/share/piper"
LOG_FILE="/tmp/conversor_$(date +%s).log"

log() {
  local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$msg"
  echo "$msg" >> "$LOG_FILE"
}

log_file() {
  local msg="[$(date '+%Y-%m-%d %H:%M:%S')] $*"
  echo "$msg" >> "$LOG_FILE"
}

converter_para_utf8() {
  local arquivo="$1"
  local arquivo_tmp="${arquivo}.utf8.tmp"

  if iconv -f UTF-8 -t UTF-8 "$arquivo" > "$arquivo_tmp"; then
    log "Texto validado e convertido para UTF-8."
    mv "$arquivo_tmp" "$arquivo"
    return 0
  fi
  rm -f "$arquivo_tmp"

  for codificacao in WINDOWS-1252 ISO-8859-1; do
    log "Convertendo texto de $codificacao para UTF-8..."
    if iconv -f "$codificacao" -t UTF-8 "$arquivo" > "$arquivo_tmp"; then
      mv "$arquivo_tmp" "$arquivo"
      return 0
    fi
    rm -f "$arquivo_tmp"
  done

  log "ERRO: não foi possível converter o texto para UTF-8"
  return 1
}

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
  echo "Uso: $0 <URL|ARQUIVO> [EN|BR] [--debug]"
  echo ""
  echo "  URL      -> Endereço HTTP/HTTPS para baixar e processar"
  echo "  ARQUIVO  -> Caminho para arquivo de texto local"
  echo ""
  echo "  EN  ->  en_US-lessac-medium"
  echo "  BR  ->  pt_BR-faber-medium (padrão)"
  echo "  --debug -> exibe os detalhes completos dos erros no terminal"
  exit 1
fi

INPUT="$1"
TIMESTAMP=$(date +%s)
DEBUG_MODE=false
PIPER_LANGUAGE="BR"

for argument in "${@:2}"; do
  case "${argument^^}" in
    --DEBUG) DEBUG_MODE=true ;;
    EN|BR) PIPER_LANGUAGE="${argument^^}" ;;
  esac
done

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
OUTPUT_TEXT="${DOMAIN}_$TIMESTAMP.txt"
OUTPUT_AUDIO="${DOMAIN}_$TIMESTAMP.wav"
case "$PIPER_LANGUAGE" in
  EN) PIPER_MODEL_NAME="en_US-lessac-medium" ;;
  BR|*) PIPER_MODEL_NAME="pt_BR-faber-medium" ;;
esac
PIPER_MODEL="${PIPER_MODELS_DIR}/${PIPER_MODEL_NAME}.onnx"

if [ ! -f "$PIPER_MODEL" ]; then
  echo "Erro: modelo '$PIPER_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR"
  exit 1
fi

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

CHUNK_DIR=$(mktemp -d)
CHUNK_PARAGRAPH_LINES=false
if [ "$INPUT_TYPE" = "URL" ]; then
  CHUNK_PARAGRAPH_LINES=true
fi
awk -v paragraph_lines="$CHUNK_PARAGRAPH_LINES" -v output_dir="$CHUNK_DIR" -v max_bytes=5000 '
  function write_paragraph(text, paragraph_bytes, filename) {
    if (text == "") return
    paragraph_bytes = length(text)
    if (chunk_bytes > 0 && chunk_bytes + paragraph_bytes > max_bytes) {
      chunk_number++
      chunk_bytes = 0
    }
    filename = sprintf("%s/chunk_%04d", output_dir, chunk_number)
    print text >> filename
    print "" >> filename
    chunk_bytes += paragraph_bytes
  }
  BEGIN { chunk_number = 1; chunk_bytes = 0 }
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

CHUNK_FILES=("${CHUNK_DIR}"/chunk_*)
TOTAL_CHUNKS=${#CHUNK_FILES[@]}
if [ ! -f "${CHUNK_FILES[0]}" ]; then
  log "ERRO: não foi possível dividir o texto em parágrafos"
  rm -rf "$CHUNK_DIR"
  exit 1
fi
CHUNK_WAVS=()
PROCESSED=0

log "Convertendo texto em áudio ($TOTAL_CHUNKS chunks)..."

for chunk in "${CHUNK_FILES[@]}"; do
  chunk_wav="${chunk}.wav"
  chunk_error="${chunk}.err"
  chunk_utf8="${chunk}.utf8"

  if ! iconv -f UTF-8 -t UTF-8 "$chunk" > "$chunk_utf8" 2>/dev/null; then
    log "ERRO: chunk $(basename "$chunk") não está em UTF-8 válido"
    rm -rf "$CHUNK_DIR"
    exit 1
  fi

  if [ "$DEBUG_MODE" = true ]; then
    printf 'DEBUG: piper --model %q --output_file %q < %q 2> %q\n' \
      "$PIPER_MODEL" "$chunk_wav" "$chunk_utf8" "$chunk_error"
  fi
  piper --model "$PIPER_MODEL" --output_file "$chunk_wav" < "$chunk_utf8" 2>"$chunk_error"
  piper_status=$?
  rm -f "$chunk_utf8"
  if [ "$piper_status" -ne 0 ]; then
    printf "\n"
    log "ERRO: falha ao gerar áudio para o chunk $(basename "$chunk") (código de saída: $piper_status)"
    if [ -s "$chunk_error" ]; then
      while IFS= read -r error_line; do
        log_file "piper: $error_line"
        if [ "$DEBUG_MODE" = true ]; then
          echo "piper: $error_line"
        fi
      done < "$chunk_error"
    else
      log_file "piper: nenhum detalhe foi retornado no stderr"
      if [ "$DEBUG_MODE" = true ]; then
        echo "piper: nenhum detalhe foi retornado no stderr"
      fi
    fi
    echo "Erro ao gerar áudio. Consulte o log: $LOG_FILE"
    rm -rf "$CHUNK_DIR"
    exit 1
  fi
  CHUNK_WAVS+=("$chunk_wav")
  PROCESSED=$((PROCESSED + 1))
  PERCENT=$(( PROCESSED * 100 / TOTAL_CHUNKS ))
  FILLED=$(( PERCENT / 2 ))
  BAR=""
  for ((k=0; k<50; k++)); do
    if (( k < FILLED )); then BAR+="="; else BAR+="-"; fi
  done
  printf "\r  Processando: [%s] %3d%%" "$BAR" "$PERCENT"
done

printf "\n"

sox_error="${CHUNK_DIR}/sox.err"
if [ "$DEBUG_MODE" = true ]; then
  printf 'DEBUG: sox'
  printf ' %q' "${CHUNK_WAVS[@]}" "$OUTPUT_AUDIO"
  printf ' 2> %q\n' "$sox_error"
fi
sox "${CHUNK_WAVS[@]}" "$OUTPUT_AUDIO" 2>"$sox_error"
sox_status=$?
if [ "$sox_status" -ne 0 ]; then
  log "ERRO: falha ao combinar os chunks em áudio (código de saída: $sox_status)"
  if [ -s "$sox_error" ]; then
    while IFS= read -r error_line; do
      log_file "sox: $error_line"
      if [ "$DEBUG_MODE" = true ]; then
        echo "sox: $error_line"
      fi
    done < "$sox_error"
  else
    log_file "sox: nenhum detalhe foi retornado no stderr"
    if [ "$DEBUG_MODE" = true ]; then
      echo "sox: nenhum detalhe foi retornado no stderr"
    fi
  fi
  rm -rf "$CHUNK_DIR"
  exit 1
fi
rm -rf "$CHUNK_DIR"

if [ ! -f "$OUTPUT_AUDIO" ]; then
  log "ERRO: falha ao gerar o arquivo de áudio final"
  exit 1
fi

log "Processo concluído!"
log "Arquivo de texto: $(pwd)/$OUTPUT_TEXT"
log "Arquivo de áudio: $(pwd)/$OUTPUT_AUDIO"
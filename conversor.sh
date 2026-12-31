#!/bin/bash

PIPER_MODELS_DIR="${HOME}/.local/share/piper"
# A voz LibriTTS reúne 904 locutores, numerados de 0 a 903
LOCUTOR_EN="${CONVERSOR_LOCUTOR_EN:-0}"
LOG_FILE="/tmp/conversor_$(date +%s).log"
RAIZ_PROJETO="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
DIR_ARTEFATOS="${RAIZ_PROJETO}/storage/artifacts"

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

# Define DIR_GERACAO. Um arquivo que já está em gen-*/text continua na mesma
# geração; qualquer outra entrada abre uma nova em AAAA/MM/DD/gen-xxxxx.
preparar_geracao() {
  local entrada=""
  local dir_data=""
  local tentativa=0

  if [ "$INPUT_TYPE" = "FILE" ]; then
    entrada=$(readlink -f "$INPUT")
    if [[ "$entrada" =~ ^(.*/[0-9]{4}/[0-9]{2}/[0-9]{2}/gen-[0-9a-f]{5})/text/[^/]+$ ]] &&
      [[ "${BASH_REMATCH[1]}" == "$DIR_ARTEFATOS"/* ]]; then
      DIR_GERACAO="${BASH_REMATCH[1]}"
      mkdir -p "$DIR_GERACAO/audio"
      return
    fi
  fi

  dir_data="${DIR_ARTEFATOS}/$(date +%Y/%m/%d)"
  mkdir -p "$dir_data" || return 1
  # mkdir sem -p falha se a pasta existir, evitando colisão entre execuções
  for ((tentativa=0; tentativa<20; tentativa++)); do
    DIR_GERACAO=$(printf '%s/gen-%05x' "$dir_data" "$(( (RANDOM << 15 | RANDOM) & 0xfffff ))")
    if mkdir "$DIR_GERACAO" 2>/dev/null; then
      mkdir "$DIR_GERACAO/text" "$DIR_GERACAO/audio"
      return
    fi
  done
  return 1
}

# Remove a geração se a execução terminou sem produzir nenhum arquivo
limpar_geracao_vazia() {
  if [ -z "$(find "$DIR_GERACAO" -type f -print -quit 2>/dev/null)" ]; then
    rmdir "$DIR_GERACAO/text" "$DIR_GERACAO/audio" "$DIR_GERACAO" 2>/dev/null
  fi
}

trim_text() {
  local text="$1"
  text="${text#"${text%%[![:space:]]*}"}"
  text="${text%"${text##*[![:space:]]}"}"
  printf '%s' "$text"
}

preparar_dialogo() {
  local arquivo="$1"
  local linha=""
  local texto=""
  local voz=""
  local numero_linha=0
  local arquivo_fala=""

  TEXT_FILES=()
  MODELS_FOR_TEXT=()

  while IFS= read -r linha || [[ -n "$linha" ]]; do
    numero_linha=$((numero_linha + 1))
    linha=$(trim_text "$linha")
    [[ -z "$linha" ]] && continue

    case "$linha" in
      A:*) voz="$PIPER_MODEL"; texto=$(trim_text "${linha#A:}") ;;
      B:*) voz="$DIALOGUE_MODEL"; texto=$(trim_text "${linha#B:}") ;;
      *)
        log "ERRO: linha $numero_linha deve começar com A: ou B:"
        return 1
        ;;
    esac

    if [ -z "$texto" ]; then
      log "ERRO: fala vazia na linha $numero_linha"
      return 1
    fi

    arquivo_fala=$(printf '%s/turn_%04d.txt' "$TRECHO_DIR" "${#TEXT_FILES[@]}")
    printf '%s\n' "$texto" > "$arquivo_fala"
    TEXT_FILES+=("$arquivo_fala")
    MODELS_FOR_TEXT+=("$voz")
  done < "$arquivo"

  if [ "${#TEXT_FILES[@]}" -eq 0 ]; then
    log "ERRO: o roteiro não contém falas A: ou B:"
    return 1
  fi
}

# Confere os arquivos da voz antes da conversão e registra o motivo da falha
validar_voz() {
  local modelo="$1"
  local config="${modelo}.json"
  local arquivo=""
  local motivo=""

  for arquivo in "$modelo" "$config"; do
    if [ ! -s "$arquivo" ]; then
      motivo="o arquivo não existe ou está vazio"
    elif head -c 512 "$arquivo" | grep -aqiE '<!doctype html|<html'; then
      motivo="o conteúdo do arquivo está incorreto; baixe novamente usando /resolve/ no lugar de /blob/ na URL"
    elif [ "$arquivo" = "$config" ] && ! python3 -m json.tool "$arquivo" >/dev/null 2>&1; then
      motivo="o arquivo não contém JSON válido; o download pode ter sido interrompido"
    fi

    if [ -n "$motivo" ]; then
      log "ERRO: voz '$(basename "$modelo" .onnx)' inválida: $motivo"
      log "Arquivo com problema: $arquivo"
      echo "Consulte o log: $LOG_FILE"
      return 1
    fi
  done
}

gerar_audio() {
  local arquivo_texto="$1"
  local modelo="$2"
  local arquivo_saida="$3"
  local arquivo_erro="$4"
  local arquivo_utf8="${arquivo_saida}.utf8"
  local status=0
  local opcoes_voz=()

  if [[ "$modelo" == */en_US-libritts-high.onnx ]]; then
    opcoes_voz=(--speaker "$LOCUTOR_EN")
  fi

  if ! iconv -f UTF-8 -t UTF-8 "$arquivo_texto" > "$arquivo_utf8" 2>/dev/null; then
    log "ERRO: texto $(basename "$arquivo_texto") não está em UTF-8 válido"
    rm -f "$arquivo_utf8"
    return 65
  fi

  if [ "$DEBUG_MODE" = true ]; then
    printf 'DEBUG: piper --model %q' "$modelo"
    [ "${#opcoes_voz[@]}" -eq 0 ] || printf ' %q' "${opcoes_voz[@]}"
    printf ' --output_file %q < %q 2> %q\n' \
      "$arquivo_saida" "$arquivo_utf8" "$arquivo_erro"
  fi

  piper --model "$modelo" "${opcoes_voz[@]}" --output_file "$arquivo_saida" < "$arquivo_utf8" 2>"$arquivo_erro"
  status=$?
  rm -f "$arquivo_utf8"
  return "$status"
}

if [ -z "$1" ]; then
  echo "Uso: $0 <URL|ARQUIVO> [EN|BR] [--dialogo] [--texto] [--debug]"
  echo ""
  echo "  URL      -> Endereço HTTP/HTTPS para baixar e processar"
  echo "  ARQUIVO  -> Caminho para arquivo de texto local"
  echo ""
  echo "  EN  ->  en_US-libritts-high (locutor: CONVERSOR_LOCUTOR_EN, 0 a 903)"
  echo "  BR  ->  pt_BR-faber-medium (padrão)"
  echo "  --dialogo -> lê roteiro local com falas A: e B:"
  echo "               (BR: Faber e Cadu; EN: LibriTTS e Bryce)"
  echo "  --texto -> salva o texto processado sem gerar áudio"
  echo "  --debug -> exibe os detalhes completos dos erros no terminal"
  exit 1
fi

INPUT="$1"
TIMESTAMP=$(date +%s)
DEBUG_MODE=false
PIPER_LANGUAGE="BR"
DIALOGUE_MODE=false
TEXT_ONLY=false

for argument in "${@:2}"; do
  case "${argument^^}" in
    --DEBUG) DEBUG_MODE=true ;;
    --DIALOGO) DIALOGUE_MODE=true ;;
    --TEXTO) TEXT_ONLY=true ;;
    EN|BR) PIPER_LANGUAGE="${argument^^}" ;;
  esac
done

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

if [ "$DIALOGUE_MODE" = true ] && [ "$INPUT_TYPE" != "FILE" ]; then
  echo "Erro: --dialogo requer um arquivo local de roteiro com falas A: e B:"
  exit 1
fi

if [ "$INPUT_TYPE" = "URL" ] && ! command -v trafilatura >/dev/null 2>&1; then
  echo "Erro: trafilatura não encontrado. Instale com: pipx install trafilatura"
  exit 1
fi

TMP_HTML="/tmp/page_$TIMESTAMP.html"
case "$PIPER_LANGUAGE" in
  EN)
    PIPER_MODEL_NAME="en_US-libritts-high"
    DIALOGUE_MODEL_NAME="en_US-bryce-medium"
    ;;
  BR|*)
    PIPER_MODEL_NAME="pt_BR-cadu-medium"
    DIALOGUE_MODEL_NAME="pt_BR-edresson-medium"
    ;;
esac
PIPER_MODEL="${PIPER_MODELS_DIR}/${PIPER_MODEL_NAME}.onnx"
DIALOGUE_MODEL="${PIPER_MODELS_DIR}/${DIALOGUE_MODEL_NAME}.onnx"

if [ "$TEXT_ONLY" != true ] && [ ! -f "$PIPER_MODEL" ]; then
  echo "Erro: modelo '$PIPER_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR"
  exit 1
fi

if [ "$DIALOGUE_MODE" = true ] && [ "$TEXT_ONLY" != true ] && [ ! -f "$DIALOGUE_MODEL" ]; then
  echo "Erro: modelo de diálogo '$DIALOGUE_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR"
  echo "Execute ./setup.sh para instalar as vozes."
  exit 1
fi

if [ "$TEXT_ONLY" != true ]; then
  validar_voz "$PIPER_MODEL" || exit 1
  if [ "$DIALOGUE_MODE" = true ]; then
    validar_voz "$DIALOGUE_MODEL" || exit 1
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
if [ "$DIALOGUE_MODE" = true ]; then
  log "Preservando o roteiro e os rótulos A:/B:."
else
  if [ "$INPUT_TYPE" = "URL" ]; then
    pos_processamento "$OUTPUT_TEXT" "$PIPER_LANGUAGE" false
  else
    pos_processamento "$OUTPUT_TEXT" "$PIPER_LANGUAGE" true
  fi
fi
log "Pós-processamento concluído."

if [ ! -s "$OUTPUT_TEXT" ]; then
  log "ERRO: nenhum texto permaneceu após o pós-processamento"
  exit 1
fi

if [ "$TEXT_ONLY" = true ]; then
  if [ "$DIALOGUE_MODE" = true ]; then
    TRECHO_DIR=$(mktemp -d)
    if ! preparar_dialogo "$OUTPUT_TEXT"; then
      rm -rf "$TRECHO_DIR"
      exit 1
    fi
    rm -rf "$TRECHO_DIR"
  fi
  log "Processo concluído (somente texto)."
  log "Arquivo de texto: $OUTPUT_TEXT"
  exit 0
fi

TRECHO_DIR=$(mktemp -d)
TEXT_FILES=()
MODELS_FOR_TEXT=()
if [ "$DIALOGUE_MODE" = true ]; then
  if ! preparar_dialogo "$OUTPUT_TEXT"; then
    rm -rf "$TRECHO_DIR"
    exit 1
  fi
else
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
fi

TOTAL_TRECHOS=${#TEXT_FILES[@]}
TRECHO_WAVS=()
PROCESSED=0

log "Convertendo texto em áudio ($TOTAL_TRECHOS segmentos)..."

for text_index in "${!TEXT_FILES[@]}"; do
  trecho="${TEXT_FILES[$text_index]}"
  model="${MODELS_FOR_TEXT[$text_index]}"
  trecho_wav=$(printf '%s/audio_%04d.wav' "$TRECHO_DIR" "$text_index")
  trecho_error="${trecho}.err"

  if gerar_audio "$trecho" "$model" "$trecho_wav" "$trecho_error"; then
    piper_status=0
  else
    piper_status=$?
  fi
  if [ "$piper_status" -ne 0 ]; then
    printf "\n"
    if [ "$piper_status" -ne 65 ]; then
      log "ERRO: falha ao gerar áudio para $(basename "$trecho") (código de saída: $piper_status)"
    fi
    if [ -s "$trecho_error" ]; then
      while IFS= read -r error_line; do
        log_file "piper: $error_line"
        if [ "$DEBUG_MODE" = true ]; then
          echo "piper: $error_line"
        fi
      done < "$trecho_error"
    else
      log_file "piper: nenhum detalhe foi retornado no stderr"
      if [ "$DEBUG_MODE" = true ]; then
        echo "piper: nenhum detalhe foi retornado no stderr"
      fi
    fi
    echo "Erro ao gerar áudio. Consulte o log: $LOG_FILE"
    rm -rf "$TRECHO_DIR"
    exit 1
  fi
  TRECHO_WAVS+=("$trecho_wav")
  PROCESSED=$((PROCESSED + 1))
  PERCENT=$(( PROCESSED * 100 / TOTAL_TRECHOS ))
  FILLED=$(( PERCENT / 2 ))
  BAR=""
  for ((k=0; k<50; k++)); do
    if (( k < FILLED )); then BAR+="="; else BAR+="-"; fi
  done
  printf "\r  Processando: [%s] %3d%%" "$BAR" "$PERCENT"
done

printf "\n"

SOX_INPUTS=("${TRECHO_WAVS[@]}")
if [ "$DIALOGUE_MODE" = true ] && [ "$TOTAL_TRECHOS" -gt 1 ]; then
  pause_wav="${TRECHO_DIR}/dialogue_pause.wav"
  pause_error="${TRECHO_DIR}/pause.err"
  if ! sox -n -r 22050 -c 1 "$pause_wav" trim 0.0 0.4 2>"$pause_error"; then
    log "ERRO: falha ao criar a pausa entre as falas"
    rm -rf "$TRECHO_DIR"
    exit 1
  fi
  SOX_INPUTS=()
  for audio_index in "${!TRECHO_WAVS[@]}"; do
    SOX_INPUTS+=("${TRECHO_WAVS[$audio_index]}")
    if [ "$audio_index" -lt "$((TOTAL_TRECHOS - 1))" ]; then
      SOX_INPUTS+=("$pause_wav")
    fi
  done
fi

sox_error="${TRECHO_DIR}/sox.err"
if [ "$DEBUG_MODE" = true ]; then
  printf 'DEBUG: sox'
  printf ' %q' "${SOX_INPUTS[@]}" "$OUTPUT_AUDIO"
  printf ' 2> %q\n' "$sox_error"
fi
sox "${SOX_INPUTS[@]}" "$OUTPUT_AUDIO" 2>"$sox_error"
sox_status=$?
if [ "$sox_status" -ne 0 ]; then
  log "ERRO: falha ao combinar os trechos em áudio (código de saída: $sox_status)"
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
  rm -rf "$TRECHO_DIR"
  exit 1
fi
rm -rf "$TRECHO_DIR"

if [ ! -f "$OUTPUT_AUDIO" ]; then
  log "ERRO: falha ao gerar o arquivo de áudio final"
  exit 1
fi

log "Processo concluído!"
log "Arquivo de texto: $OUTPUT_TEXT"
log "Arquivo de áudio: $OUTPUT_AUDIO"
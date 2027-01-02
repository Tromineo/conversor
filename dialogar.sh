#!/bin/bash

PIPER_MODELS_DIR="${HOME}/.local/share/piper"
LOCUTOR_EN="${CONVERSOR_LOCUTOR_EN:-0}"
AMOSTRA_VOZ="${CONVERSOR_AMOSTRA_VOZ:-${HOME}/minha_voz.wav}"
DIR_XTTS="${CONVERSOR_DIR_XTTS:-${HOME}/xtts/modelos}"
LOG_FILE="/tmp/dialogar_$(date +%s).log"
RAIZ_PROJETO="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
DIR_ARTEFATOS="${RAIZ_PROJETO}/storage/artifacts"
source "$RAIZ_PROJETO/audio_comum.sh"

uso() {
  echo "Uso: $0 <roteiro.txt> [EN|BR] [--minha-voz|--piper] [--debug]"
  echo "  Gera áudio WAV de um roteiro com falas A: e B:."
  echo "  BR (padrão): voz A clonada (ou Piper com --piper), voz B Edresson."
  echo "  EN: LibriTTS na voz A e Bryce na voz B; --minha-voz usa XTTS na A."
}

if [ "$#" -eq 0 ] || [ "$1" = "--help" ] || [ "$1" = "-h" ]; then
  uso
  exit 0
fi

INPUT="$1"
shift
TIMESTAMP=$(date +%s)
DEBUG_MODE=false
PIPER_LANGUAGE="BR"
MINHA_VOZ=auto

while [ "$#" -gt 0 ]; do
  case "${1^^}" in
    EN|BR) PIPER_LANGUAGE="${1^^}"; shift ;;
    --MINHA-VOZ) MINHA_VOZ=true; shift ;;
    --PIPER) MINHA_VOZ=false; shift ;;
    --DEBUG) DEBUG_MODE=true; shift ;;
    *) echo "Erro: parâmetro desconhecido: $1" >&2; uso >&2; exit 1 ;;
  esac
done

[ -f "$INPUT" ] || { echo "Erro: roteiro não encontrado: $INPUT" >&2; exit 1; }
[ -s "$INPUT" ] || { echo "Erro: roteiro vazio: $INPUT" >&2; exit 1; }

if [ "$MINHA_VOZ" = auto ]; then
  if [ "$PIPER_LANGUAGE" = "BR" ]; then MINHA_VOZ=true; else MINHA_VOZ=false; fi
fi
if [ "$PIPER_LANGUAGE" = "EN" ] && ! [[ "$LOCUTOR_EN" =~ ^(0|[1-9][0-9]?|[1-8][0-9]{2}|90[0-3])$ ]]; then
  echo "Erro: CONVERSOR_LOCUTOR_EN deve ser um número de 0 a 903" >&2
  exit 1
fi

case "$PIPER_LANGUAGE" in
  EN)
    PIPER_MODEL_NAME="en_US-libritts-high"
    DIALOGUE_MODEL_NAME="en_US-bryce-medium"
    ;;
  BR)
    PIPER_MODEL_NAME="pt_BR-cadu-medium"
    DIALOGUE_MODEL_NAME="pt_BR-edresson-medium"
    ;;
esac
PIPER_MODEL="${PIPER_MODELS_DIR}/${PIPER_MODEL_NAME}.onnx"
DIALOGUE_MODEL="${PIPER_MODELS_DIR}/${DIALOGUE_MODEL_NAME}.onnx"

if [ "$MINHA_VOZ" = true ]; then
  validar_minha_voz || exit 1
  PIPER_MODEL="$AMOSTRA_VOZ"
elif [ ! -f "$PIPER_MODEL" ]; then
  echo "Erro: modelo '$PIPER_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR" >&2
  exit 1
else
  validar_voz "$PIPER_MODEL" || exit 1
fi
if [ ! -f "$DIALOGUE_MODEL" ]; then
  echo "Erro: modelo de diálogo '$DIALOGUE_MODEL_NAME' não encontrado em $PIPER_MODELS_DIR" >&2
  echo "Execute ./setup.sh para instalar as vozes." >&2
  exit 1
fi
validar_voz "$DIALOGUE_MODEL" || exit 1

INPUT_TYPE="FILE"
DOMAIN=$(basename "$INPUT" | sed 's/\.[^.]*$//')
if ! preparar_geracao; then
  log "ERRO: não foi possível criar a pasta da geração em $DIR_ARTEFATOS"
  exit 1
fi
trap limpar_geracao_vazia EXIT
OUTPUT_TEXT="${DIR_GERACAO}/text/${DOMAIN}_${TIMESTAMP}.txt"
OUTPUT_AUDIO="${DIR_GERACAO}/audio/${DOMAIN}_${TIMESTAMP}.wav"
cp "$INPUT" "$OUTPUT_TEXT"
if ! converter_para_utf8 "$OUTPUT_TEXT"; then
  exit 1
fi
log "Roteiro salvo em: $OUTPUT_TEXT"

TRECHO_DIR=$(mktemp -d)
TEXT_FILES=()
MODELS_FOR_TEXT=()
numero_linha=0
while IFS= read -r linha || [[ -n "$linha" ]]; do
  numero_linha=$((numero_linha + 1))
  linha=$(trim_text "$linha")
  [[ -z "$linha" ]] && continue

  case "$linha" in
    A:*) voz="$PIPER_MODEL"; texto=$(trim_text "${linha#A:}") ;;
    B:*) voz="$DIALOGUE_MODEL"; texto=$(trim_text "${linha#B:}") ;;
    *)
      log "ERRO: linha $numero_linha deve começar com A: ou B:"
      rm -rf "$TRECHO_DIR"
      exit 1
      ;;
  esac
  if [ -z "$texto" ]; then
    log "ERRO: fala vazia na linha $numero_linha"
    rm -rf "$TRECHO_DIR"
    exit 1
  fi

  arquivo_fala=$(printf '%s/turn_%04d.txt' "$TRECHO_DIR" "${#TEXT_FILES[@]}")
  printf '%s\n' "$texto" > "$arquivo_fala"
  TEXT_FILES+=("$arquivo_fala")
  MODELS_FOR_TEXT+=("$voz")
done < "$OUTPUT_TEXT"

if [ "${#TEXT_FILES[@]}" -eq 0 ]; then
  log "ERRO: o roteiro não contém falas A: ou B:"
  rm -rf "$TRECHO_DIR"
  exit 1
fi
PAUSA_ENTRE_SEGMENTOS=true
renderizar_audio

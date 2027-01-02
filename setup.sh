#!/usr/bin/env bash
# Prepara o ambiente dos scripts de conversão e diálogo. Pode ser executado mais de uma vez.

set -Eeuo pipefail

RAIZ_PROJETO="$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")"
DIR_VOZES="${HOME}/.local/share/piper"
URL_VOZES="https://huggingface.co/rhasspy/piper-voices/resolve/main"
VOZES=(
  "pt/pt_BR/faber/medium/pt_BR-faber-medium"
  "pt/pt_BR/cadu/medium/pt_BR-cadu-medium"
  "pt/pt_BR/edresson/medium/pt_BR-edresson-medium"
  "en/en_US/libritts/high/en_US-libritts-high"
  "en/en_US/bryce/medium/en_US-bryce-medium"
)

# O pipx instala os comandos aqui, mesmo que a pasta ainda não esteja no PATH
PATH_ORIGINAL="$PATH"
export PATH="${HOME}/.local/bin:${PATH}"

erro() {
  printf 'Erro: %s\n' "$1" >&2
  exit 1
}

tem() {
  command -v "$1" >/dev/null 2>&1
}

instalar_pacotes() {
  local pacotes=()
  local sudo_cmd=()

  tem curl || pacotes+=(curl)
  tem sox || pacotes+=(sox)
  tem python3 || pacotes+=(python3)
  tem perl || pacotes+=(perl)
  tem iconv || pacotes+=(libc-bin)
  if ! tem piper || ! tem trafilatura; then
    tem pipx || pacotes+=(pipx)
  fi

  if [ "${#pacotes[@]}" -eq 0 ]; then
    echo "  Pacotes do sistema: ok"
    return
  fi

  tem apt-get || erro "apt-get não encontrado; instale manualmente: ${pacotes[*]}"
  if [ "$EUID" -ne 0 ]; then
    tem sudo || erro "sudo não encontrado; instale como root: ${pacotes[*]}"
    sudo_cmd=(sudo)
  fi
  echo "  Instalando: ${pacotes[*]}"
  "${sudo_cmd[@]}" apt-get update
  "${sudo_cmd[@]}" apt-get install -y "${pacotes[@]}"
}

instalar_com_pipx() {
  local comando="$1"
  local pacote="$2"

  if tem "$comando"; then
    echo "  $comando: ok"
    return
  fi
  echo "  Instalando $pacote"
  pipx install "$pacote"
  tem "$comando" || erro "$pacote foi instalado, mas o comando '$comando' não foi encontrado"
}

baixar_voz() {
  local voz="$1"
  local extensao=""
  local destino=""

  for extensao in onnx onnx.json; do
    destino="${DIR_VOZES}/${voz##*/}.${extensao}"
    if [ -s "$destino" ]; then
      echo "  ${destino##*/}: ok"
      continue
    fi
    echo "  Baixando ${destino##*/}"
    # Baixa em .part para que uma interrupção não deixe um modelo incompleto
    curl -fL --progress-bar "${URL_VOZES}/${voz}.${extensao}" -o "${destino}.part" ||
      erro "falha ao baixar ${destino##*/}"
    mv "${destino}.part" "$destino"
  done
}

echo "[1/4] Pacotes do sistema"
instalar_pacotes

echo "[2/4] Piper e Trafilatura"
instalar_com_pipx piper piper-tts
instalar_com_pipx trafilatura trafilatura

echo "[3/4] Vozes em $DIR_VOZES"
mkdir -p "$DIR_VOZES"
for voz in "${VOZES[@]}"; do
  baixar_voz "$voz"
done

echo "[4/4] Diretórios e permissões"
# As pastas AAAA/MM/DD/gen-xxxxx são criadas pelos scripts de conversão a cada execução
mkdir -p "$RAIZ_PROJETO/storage/artifacts"
chmod +x "$RAIZ_PROJETO/conversor.sh" "$RAIZ_PROJETO/dialogar.sh" "$RAIZ_PROJETO/roteirizar.sh"
echo "  storage/artifacts: ok"

echo
echo "Ambiente pronto."
if ! PATH="$PATH_ORIGINAL" command -v piper >/dev/null 2>&1 ||
  ! PATH="$PATH_ORIGINAL" command -v trafilatura >/dev/null 2>&1; then
  echo "Aviso: adicione ~/.local/bin ao PATH (pipx ensurepath) e abra um novo terminal."
fi
if [ -z "${ANTHROPIC_API_KEY:-}" ] &&
  ! grep -qE '^(export )?ANTHROPIC_API_KEY=.' "$RAIZ_PROJETO/.env" 2>/dev/null; then
  echo "Aviso: para usar o roteirizar.sh, defina ANTHROPIC_API_KEY no arquivo .env."
fi

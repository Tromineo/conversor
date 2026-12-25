# conversor.sh

Script Bash que converte texto para áudio WAV usando o [Piper TTS](https://github.com/rhasspy/piper) localmente. Suporta duas formas de entrada:
- **URLs**: Baixa o conteúdo, extrai o texto do HTML e converte para áudio
- **Arquivos locais**: Lê arquivos de texto diretamente e converte para áudio

## Dependências

- **curl** — download do HTML
- **python3** — preparação de requisições e validação da resposta do roteirizador
- **iconv** — conversão do texto para UTF-8
- **trafilatura** — extração do artigo a partir do HTML
- **piper** — conversão de texto para fala (TTS local)
- **sox** — concatenação dos arquivos WAV gerados por trecho

Instalação das dependências (Debian/Ubuntu):

```bash
sudo apt install curl sox pipx python3
pipx install piper-tts
pipx install trafilatura
```

O comando `iconv` normalmente é instalado pelo pacote `libc-bin` em sistemas Debian/Ubuntu.

### Modelos de voz

Os modelos devem estar em `~/.local/share/piper/`. Cada modelo requer dois arquivos: `.onnx` e `.onnx.json`.

**Português brasileiro (BR):**
```bash
mkdir -p ~/.local/share/piper
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/faber/medium/pt_BR-faber-medium.onnx
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/faber/medium/pt_BR-faber-medium.onnx.json
```

**Voz Cadu para falas B em diálogos:**
```bash
mkdir -p ~/.local/share/piper
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/cadu/medium/pt_BR-cadu-medium.onnx \
  -o ~/.local/share/piper/pt_BR-cadu-medium.onnx
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/cadu/medium/pt_BR-cadu-medium.onnx.json \
  -o ~/.local/share/piper/pt_BR-cadu-medium.onnx.json
```

**Inglês americano (EN):**
```bash
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/en_US-lessac-medium.onnx
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/medium/en_US-lessac-medium.onnx.json
```

## Uso

```bash
./conversor.sh <URL|ARQUIVO> [EN|BR] [--dialogo] [--texto] [--debug]
```

**Parâmetros:**
- `URL|ARQUIVO` — Endereço HTTP/HTTPS ou caminho para arquivo de texto local
- `[EN|BR]` — Idioma/modelo (opcional, padrão: `BR`)
- `[--dialogo]` — Trata um arquivo local como roteiro manual A:/B:, com Faber e Cadu
- `[--texto]` — Salva o texto processado e encerra sem gerar WAV
- `[--debug]` — Exibe no terminal os detalhes completos de erros do `piper` e do `sox`

Os parâmetros `EN`, `BR`, `--dialogo`, `--texto` e `--debug` podem ser informados após a URL ou arquivo, em qualquer ordem. Se o idioma for omitido, o modelo `BR` será usado por padrão. O modo `--dialogo` aceita somente arquivo local em português brasileiro. Com `--texto`, não é necessário ter modelos de voz instalados.

| Parâmetro | Modelo utilizado |
|---|---|
| `BR` (padrão) | `pt_BR-faber-medium` |
| `EN` | `en_US-lessac-medium` |

### Exemplos

#### Com URLs
```bash
# Português brasileiro (padrão)
./conversor.sh https://exemplo.com/artigo

# Português brasileiro (explícito)
./conversor.sh https://exemplo.com/artigo BR

# Inglês americano
./conversor.sh https://exemplo.com/artigo EN

# Extrair e salvar apenas o texto
./conversor.sh https://exemplo.com/artigo --texto

# Português brasileiro com detalhes completos de erro no terminal
./conversor.sh https://exemplo.com/artigo BR --debug
```

#### Com Arquivos Locais
```bash
# Arquivo local em português (padrão)
./conversor.sh ~/documentos/meu-texto.txt

# Arquivo local em português (explícito)
./conversor.sh /caminho/para/arquivo.txt BR

# Arquivo local em inglês
./conversor.sh ~/Downloads/documento.txt EN

# Arquivo local com modo de depuração
./conversor.sh ~/Downloads/documento.txt --debug

# Roteiro manual de diálogo, uma fala por linha
./conversor.sh ~/documentos/dialogo.txt --dialogo

# Processar um arquivo local sem gerar áudio
./conversor.sh ~/documentos/artigo.txt --texto
```

No roteiro, cada linha não vazia deve começar com `A:` ou `B:`. A voz A usa Faber e a voz B usa Cadu; os rótulos não são falados. Linhas vazias são ignoradas. O texto original, incluindo os rótulos, é salvo junto com o WAV.

Com `--texto`, o script ainda extrai e limpa o conteúdo, salva o `.txt` no diretório atual e encerra sem chamar Piper ou SoX.

## Roteirização automática

`roteirizar.sh` recebe o `.txt` limpo e chama diretamente a Anthropic Messages API. Por padrão usa `claude-sonnet-5-6`; o texto é enviado à Anthropic e o uso da API pode gerar cobrança. A saída `nome.dialogo.txt` é criada ao lado da entrada e não sobrescreve arquivos existentes.

```bash
./roteirizar.sh <texto.txt> [--output arquivo.dialogo.txt] [--model modelo]
```

Defina a chave no terminal sem colocá-la no script nem no Git:
```bash
read -rsp 'Chave da Anthropic: ' ANTHROPIC_API_KEY
printf '\n'
export ANTHROPIC_API_KEY
```

Pipeline completo:
```bash
# Extrair e limpar o artigo
./conversor.sh https://exemplo.com/artigo --texto

# Gerar um roteiro .dialogo.txt a partir do .txt criado acima
./roteirizar.sh exemplo.com_TIMESTAMP.txt

# Converter o roteiro em áudio com Faber e Cadu
./conversor.sh exemplo.com_TIMESTAMP.dialogo.txt --dialogo

# Remover a chave do ambiente ao terminar
unset ANTHROPIC_API_KEY
```

O roteirizador agrupa linhas/parágrafos em trechos de até 40.000 caracteres por padrão, valida cada fala no formato `A:`/`B:` e só grava a saída completa quando todos os trechos passam. `ANTHROPIC_MODEL`, `ANTHROPIC_MAX_TOKENS` e `ANTHROPIC_TRECHO_CHARS` podem ajustar modelo e limites.

## Saída

O script salva o texto no diretório atual. No modo de áudio, também gera um WAV; com `--texto`, nenhum WAV é criado. Os arquivos usam o domínio ou nome do arquivo de entrada e um timestamp:

| Arquivo | Descrição |
|---|---|
| `<dominio>_<timestamp>.txt` | Texto extraído da página |
| `<dominio>_<timestamp>.wav` | Áudio gerado a partir do texto |

## Fluxo de execução

### Com URLs
1. Recebe a URL e opcionalmente o idioma do modelo (`EN` ou `BR`)
2. Valida o modelo selecionado em `~/.local/share/piper/`
3. Faz download do HTML com `curl`
4. Substitui blocos de código por um aviso e extrai o artigo com `trafilatura`; tabelas são convertidas em frases com os nomes das colunas
5. Valida e converte o texto para UTF-8 com `iconv`
6. Aplica pós-processamento Unicode, preservando os parágrafos
7. Converte o texto em áudio WAV com `piper` em trechos de parágrafos inteiros
8. Concatena trechos de áudio com `sox`

### Com Arquivos Locais
1. Recebe o caminho do arquivo e opcionalmente o idioma do modelo (`EN` ou `BR`)
2. Valida que o arquivo existe e não está vazio
3. Valida o modelo selecionado em `~/.local/share/piper/`
4. Copia o arquivo de texto para processamento
5. Valida e converte o texto para UTF-8 com `iconv`
6. Aplica pós-processamento Unicode e reúne quebras de linha dentro de cada parágrafo
7. Converte o texto em áudio WAV com `piper` em trechos de parágrafos inteiros
8. Concatena trechos de áudio com `sox`

### Com `--dialogo`
1. Recebe um arquivo local de roteiro manual
2. Valida que cada linha não vazia começa com `A:` ou `B:` e preserva o texto
3. Gera cada fala com Faber (A) ou Cadu (B)
4. Insere pausas de 0,4 segundo entre as falas e concatena o áudio com `sox`

### Com `--texto`
1. Lê o arquivo local ou extrai o artigo da URL
2. Valida e limpa o conteúdo conforme o fluxo normal
3. Salva o `.txt` e encerra sem exigir modelos de voz ou chamar Piper/SoX

## Tratamento de erros

O script valida cada etapa e encerra com mensagem de erro caso:
- Nenhuma URL seja fornecida
- O modelo de voz selecionado não seja encontrado em `~/.local/share/piper/`
- O download do HTML falhe ou retorne vazio
- A extração de texto gere arquivo vazio
- A conversão do texto para UTF-8 falhe
- O arquivo de áudio não seja criado
- O roteiro de diálogo contenha uma linha sem `A:` ou `B:`, uma fala vazia ou esteja sem falas
- A voz Cadu não seja encontrada ao usar `--dialogo`
- `--dialogo` seja usado com URL ou idioma `EN`

Os detalhes técnicos retornados pelo `piper` e pelo `sox` são sempre registrados em `/tmp/conversor_<timestamp>.log`. Por padrão, o terminal exibe apenas um resumo do erro. Para exibir os detalhes completos também no terminal, use o parâmetro `--debug`.

## Permissões

Certifique-se de que o script tem permissão de execução:

```bash
chmod +x conversor.sh
```

## Changelog

### v2.1.0
-  **Novo**: Suporte a arquivos locais em texto
-  **Novo**: Detecção automática de tipo de entrada (URL vs arquivo local)
-  Sem necessidade de flags - o tipo é detectado automaticamente
-  Melhorado: Tratamento de erros para ambos os modos
-  Melhorado: Limpeza automática de arquivos temporários
-  Documentação atualizada

### v2.0.0
- Substituição do `gtts-cli` pelo `piper` (TTS local, sem internet)
- Saída alterada de MP3 para WAV
- Adicionado segundo parâmetro `[EN|BR]` para seleção do modelo de voz
- Adicionado monitoramento de progresso durante a conversão

### v1.0.0
- Download de HTML via `curl`
- Extração de texto com `lynx`
- Geração de áudio MP3 com `gtts-cli`
- Validação de entradas e saídas em cada etapa
- Nome dos arquivos de saída baseado em domínio + timestamp

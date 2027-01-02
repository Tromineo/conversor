# conversor.sh

O projeto separa três etapas: `conversor.sh` extrai e limpa texto de URLs ou arquivos e pode gerar narração em uma voz; `roteirizar.sh` transforma o texto em diálogo com a Anthropic; `dialogar.sh` converte um roteiro A/B em áudio com duas vozes.

## Instalação

```bash
./setup.sh
```

O script pode ser executado mais de uma vez: instala apenas o que faltar (via `apt` e `pipx`), baixa as vozes ausentes e cria `storage/artifacts/`. Os passos manuais estão descritos abaixo.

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

**Voz Faber (legada; não usada pelos fluxos padrão):**
```bash
mkdir -p ~/.local/share/piper
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/faber/medium/pt_BR-faber-medium.onnx
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/faber/medium/pt_BR-faber-medium.onnx.json
```

**Voz Cadu para narração com `--piper` e falas A de diálogos:**
```bash
mkdir -p ~/.local/share/piper
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/cadu/medium/pt_BR-cadu-medium.onnx \
  -o ~/.local/share/piper/pt_BR-cadu-medium.onnx
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/cadu/medium/pt_BR-cadu-medium.onnx.json \
  -o ~/.local/share/piper/pt_BR-cadu-medium.onnx.json
```

**Voz Edresson para falas B em diálogos:**
```bash
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/edresson/medium/pt_BR-edresson-medium.onnx \
  -o ~/.local/share/piper/pt_BR-edresson-medium.onnx
curl -fL \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/pt/pt_BR/edresson/medium/pt_BR-edresson-medium.onnx.json \
  -o ~/.local/share/piper/pt_BR-edresson-medium.onnx.json
```

**Inglês americano (EN):**
```bash
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/libritts/high/en_US-libritts-high.onnx
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/libritts/high/en_US-libritts-high.onnx.json
```

**Voz Bryce para falas B em diálogos em inglês:**
```bash
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/bryce/medium/en_US-bryce-medium.onnx
wget -P ~/.local/share/piper \
  https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/bryce/medium/en_US-bryce-medium.onnx.json
```

## Uso

```bash
./conversor.sh <URL|ARQUIVO> [EN|BR] [--minha-voz|--piper] [--texto] [--debug]
./dialogar.sh <roteiro.txt> [EN|BR] [--minha-voz|--piper] [--debug]
```

`conversor.sh` extrai e limpa artigos de URLs ou arquivos locais. Por padrão, gera narração em uma voz; `--texto` salva apenas o texto. `dialogar.sh` recebe um roteiro local, com cada fala prefixada por `A:` ou `B:`, e gera um WAV com vozes alternadas. A antiga opção `conversor.sh --dialogo` foi substituída por esse comando.

O idioma padrão é `BR`. Em português, a narração e a voz A de diálogo usam a voz clonada configurada localmente; `--piper` usa Cadu. Em inglês, a voz A usa LibriTTS; `--minha-voz` habilita a voz clonada. A voz B do diálogo é Edresson em português e Bryce em inglês. `--texto` dispensa os modelos de voz.

A voz clonada requer uma gravação em `~/minha_voz.wav`, o modelo XTTS em `~/xtts/modelos` e a imagem Docker `xtts-local`. Os caminhos podem ser definidos por `CONVERSOR_AMOSTRA_VOZ` e `CONVERSOR_DIR_XTTS`. Se não tiver XTTS configurado, use `--piper` para a voz A em português.

| Idioma | Voz A / narração | Voz B no diálogo |
|---|---|---|
| `BR` (padrão) | XTTS clonada (padrão) ou Cadu (`--piper`) | Edresson |
| `EN` | LibriTTS (ou XTTS com `--minha-voz`) | Bryce |

A LibriTTS reúne 904 locutores. O padrão é `0`; para escolher outro (de 0 a 903), use:

```bash
CONVERSOR_LOCUTOR_EN=1 ./dialogar.sh dialogo.txt EN
```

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
./dialogar.sh ~/documentos/dialogo.txt

# Roteiro de diálogo em inglês
./dialogar.sh ~/documentos/dialogue.txt EN

# Processar um arquivo local sem gerar áudio
./conversor.sh ~/documentos/artigo.txt --texto
```

No roteiro de `dialogar.sh`, cada linha não vazia deve começar com `A:` ou `B:`. Em português, A usa XTTS (ou Cadu com `--piper`) e B usa Edresson; em inglês, A usa LibriTTS e B usa Bryce (ou XTTS com `--minha-voz`). Os rótulos não são falados e linhas vazias são ignoradas. O roteiro é salvo junto com o WAV.

Com `--texto`, o script ainda extrai e limpa o conteúdo, salva o `.txt` na pasta da geração e encerra sem chamar Piper ou SoX.

## Roteirização automática

`roteirizar.sh` recebe o `.txt` limpo e chama diretamente a Anthropic Messages API. Por padrão usa `claude-sonnet-5-6`; o texto é enviado à Anthropic e o uso da API pode gerar cobrança. A saída `nome.dialogo.txt` é criada ao lado da entrada e não sobrescreve arquivos existentes.

```bash
./roteirizar.sh <texto.txt> [EN|BR] [--output arquivo.dialogo.txt] [--model modelo]
```

O roteiro é escrito em português por padrão; com `EN`, em inglês.

Coloque a chave no arquivo `.env` da pasta do projeto, que já é ignorado pelo Git:
```bash
ANTHROPIC_API_KEY=sua-chave
```

Ou defina-a somente no terminal; nesse caso, ela tem prioridade sobre o `.env`:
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
# (use o caminho exibido em "Arquivo de texto:")
./roteirizar.sh storage/artifacts/AAAA/MM/DD/gen-xxxxx/text/exemplo.com_TIMESTAMP.txt

# Converter o roteiro em áudio com duas vozes
# O WAV fica na pasta audio/ da mesma geração
./dialogar.sh storage/artifacts/AAAA/MM/DD/gen-xxxxx/text/exemplo.com_TIMESTAMP.dialogo.txt

# Se definiu a chave no terminal, remova-a ao terminar
unset ANTHROPIC_API_KEY
```

Para um artigo em inglês, informe `EN` nas três etapas:
```bash
./conversor.sh https://example.com/article EN --texto
./roteirizar.sh <caminho-do-texto>.txt EN
./dialogar.sh <caminho-do-texto>.dialogo.txt EN
```

O roteirizador agrupa linhas/parágrafos em trechos de até 40.000 caracteres por padrão, valida cada fala no formato `A:`/`B:` e só grava a saída completa quando todos os trechos passam. `ANTHROPIC_MODEL`, `ANTHROPIC_MAX_TOKENS` e `ANTHROPIC_TRECHO_CHARS` podem ajustar modelo e limites.

## Saída

Cada execução cria uma geração dentro da pasta do projeto, seja qual for o diretório atual:

```text
storage/artifacts/AAAA/MM/DD/gen-xxxxx/
├── text/
└── audio/
```

Se a entrada já estiver em `gen-xxxxx/text/`, a mesma geração é reaproveitada. No modo de áudio, também gera um WAV; com `--texto`, nenhum WAV é criado. Os arquivos usam o domínio ou nome do arquivo de entrada e um timestamp:

| Arquivo | Descrição |
|---|---|
| `text/<dominio>_<timestamp>.txt` | Texto extraído da página |
| `audio/<dominio>_<timestamp>.wav` | Áudio gerado a partir do texto |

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

### Com `dialogar.sh`
1. Recebe um arquivo local de roteiro manual
2. Valida que cada linha não vazia começa com `A:` ou `B:` e preserva o texto
3. Gera cada fala com XTTS ou Cadu (A) e Edresson (B); com `EN`, LibriTTS (A) e Bryce (B)
4. Insere pausas de 0,4 segundo entre as falas e concatena o áudio com `sox`

### Com `--texto`
1. Lê o arquivo local ou extrai o artigo da URL
2. Valida e limpa o conteúdo conforme o fluxo normal
3. Salva o `.txt` e encerra sem exigir modelos de voz ou chamar Piper/SoX

## Tratamento de erros

Os scripts validam as etapas e encerram com mensagem de erro caso:
- Nenhuma URL ou arquivo seja fornecido
- O modelo de voz selecionado não seja encontrado em `~/.local/share/piper/`
- O download do HTML falhe ou retorne vazio
- A extração de texto gere arquivo vazio
- A conversão do texto para UTF-8 falhe
- O arquivo de áudio não seja criado
- O roteiro fornecido a `dialogar.sh` tenha uma fala sem o rótulo `A:` ou `B:`, ou sem texto
- A voz B do idioma (Edresson ou Bryce) não seja encontrada ao usar `dialogar.sh`

Os detalhes técnicos do conversor são registrados em `/tmp/conversor_<timestamp>.log`; os de diálogo, em `/tmp/dialogar_<timestamp>.log`. Use `--debug` para exibir os detalhes completos no terminal.

## Permissões

Certifique-se de que o script tem permissão de execução:

```bash
chmod +x conversor.sh dialogar.sh roteirizar.sh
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

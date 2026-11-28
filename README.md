# Plany

O Plany é um editor de planilhas leve e visual, feito em Lua com LÖVE. Organize informações em colunas tipadas e use cálculos guiados, sem precisar escrever fórmulas.

> Esta é a primeira versão do projeto. Os arquivos ficam na memória durante a sessão; salve uma cópia com a exportação `.plany` ou `.xlsx`.

## Recursos

- Colunas de texto, número, checkbox e status.
- Edição de células e nomes de colunas.
- Cálculos guiados entre duas colunas: soma, subtração, multiplicação e divisão.
- Ordenação crescente e decrescente clicando no cabeçalho.
- Filtros para status e registros marcados.
- Formatação de moeda e barras de progresso para colunas numéricas.
- Desfazer e refazer alterações com `Ctrl+Z` e `Ctrl+Y`.
- Exclusão de linhas e colunas.
- Temas claro e escuro.
- Exportação para `.plany` e `.xlsx`, além da abertura desses formatos.

## Requisitos

- [LÖVE 11.4](https://love2d.org/) ou versão compatível.

Não é necessário instalar Lua separadamente para executar o projeto com o LÖVE.

## Executar

Com o LÖVE instalado e disponível no `PATH`, abra um terminal na pasta do projeto e execute:

```powershell
love .
```

Também é possível abrir a pasta do projeto com o aplicativo LÖVE ou iniciar o arquivo `Plany.love`, se estiver disponível.

## Começar uma planilha

Na homepage:

1. Selecione **Nova planilha** e dê um nome.
2. Use o ícone **Adicionar** na barra lateral para inserir linhas e colunas ou criar um cálculo.
3. Clique duas vezes numa célula ou selecione-a e pressione `Enter` para editar. Também é possível começar a digitar com uma célula selecionada.
4. Clique no cabeçalho para ordenar; clique novamente para alternar a direção.
5. Clique com o botão direito no cabeçalho ou no ícone do tipo para abrir as opções da coluna.

### Controles

| Ação | Controle |
| --- | --- |
| Editar a célula selecionada | `Enter` ou clique duplo |
| Confirmar uma edição | `Enter` |
| Navegar entre células | Setas e `Tab` |
| Desfazer / refazer | `Ctrl+Z` / `Ctrl+Y` |
| Cancelar uma edição ou fechar um painel | `Esc` |
| Ordenar uma coluna | Clique no cabeçalho |
| Abrir opções da coluna | Clique no ícone do cabeçalho ou botão direito |
| Excluir uma linha | Passe o mouse sobre o número da linha e clique na lixeira |

## Cálculos

Crie uma coluna de cálculo pelo painel **Adicionar**. Escolha uma operação e duas colunas de origem; o Plany atualiza o resultado conforme os dados mudam. Não é necessário digitar fórmulas.

## Abrir e exportar arquivos

Na homepage, selecione **Abrir arquivo**, cole ou digite o caminho completo para um arquivo `.plany` ou `.xlsx` e pressione `Enter`. `Ctrl+V` cola o caminho da área de transferência. Também são aceitos caminhos copiados do Explorer entre aspas.

- **`.plany`** preserva os dados, tipos e configurações das colunas, incluindo cálculos e formatação.
- **`.xlsx`** importa a primeira aba e usa a primeira linha como cabeçalho. Valores numéricos, texto, caixas booleanas e formatação monetária são reconhecidos quando disponíveis. Fórmulas do Excel não são executadas pelo Plany; os valores presentes no arquivo são importados.
- A exportação **`.xlsx`** gera um arquivo compatível com Excel. Colunas de cálculo são exportadas como valores.
- Os arquivos exportados são salvos em `exports`, dentro do diretório de dados do Plany. Use **Adicionar → Abrir pasta de exportação** para abrir essa pasta.

## Estrutura do projeto

```text
.
├── conf.lua
├── main.lua
└── src/
    ├── export.lua
    ├── grid.lua
    ├── home.lua
    ├── import.lua
    ├── sidebar.lua
    └── ui.lua
```

## Limitações atuais

- A abertura do arquivo usa um campo para colar ou digitar o caminho; ainda não há seletor visual de arquivos.
- De arquivos `.xlsx`, somente a primeira aba é importada.
- O Plany não interpreta nem calcula fórmulas do Excel.
- Não há salvamento automático; exporte o arquivo para guardar seu trabalho.

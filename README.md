# RV32I-SYSTOLIC_ARRAY-COPROCESS
Repositório para projeto orientado do módulo avançado do CIDIGITAL

Neste projeto é desenvolvido o sistema digital para uma solução de aceleração de multiplicação de matrizes com o **coprocessador** de **matriz sistólica** controlado por um processador **RISC-V** e acesso a memória com controle dedicado por um módulo **DMA**. O objetivo do projeto é simular o fluxo de desenvolvimento real em projetos de Asics passando pelas etapas de concepção, especificação, descrição da micro arquitetura, implementação, verificação e validação, para isso é proposta uma metodologia de projeto que compreende as fases do fluxo a partir da divisão das etapas e produção da documentação. Neste ==README== é feita a síntese do projeto com a apresentação do conceito da arquitetura proposta para a documentação e documentos que são produzidos no processo, para informações mais detalhadas as documentações correspondentes devem ser consultadas.

---
## Organização
A documentação é dividida e controlada nos seguintes arquivos:
- **Documento de especificação e micro arquitetura**: Contempla a especificação do projeto RTL com a descrição detalhada do produto, arquitetura, requisitos funcionais, interfaces e protocolos definidos. Este documento é armazenado no **overleaf** e organizado por todos.
- **Plano de verificação**: O plano de verificação organiza a arquitetura do ambiente de verificação UVM, definição de testes e resultados da operação e métricas de cobertura funcional e de código. Este documento é armazenado no **overleaf** e organizado por todos.
- **Diagramas**: Micro arquitetura detalhada desenvolvida no **drawio** e atualmente armazenados no drive.

---
## Organização do Git

O versionamento do projeto é feito com o **GITHUB** e a organização do repositório é dividida em:
- **main**: Versão estável e validada do projeto, é atualizada somente a partir da branch **develop** após a revisão e aprovação dos membros.
- **develop**: Branch de desenvolvimento que agrupa todas alterações oriundas das branchs de trabalho, toda branch de _feature_, _fix_ ou _refactor_ deve ser **mergeada** para develop
- **Branchs de trabalho** Branchs dedicadas ao desenvolvimento do projeto que devem seguir a especificação de nomeclatura de branchs do projeto 

 A nomeclatura de branchs é organizada no formato **tag**/nome_da_branch onde temos as **4** tags definidas abaixo:

 | Branch   | Função                                                                    |
| -------- | ------------------------------------------------------------------------- |
| feat     | Adição de uma **nova funcionalidade** ao projeto                          |
| fix      | Correção de um **bug**                                                    |
| refactor | Refatoração de código que **não** corrige bugs nem adiciona novas funções |
| docs     | Mudanças apenas na **documentação**                                       |

A nomeclatura de commits pode seguir o padrão de git semântico usando como base a referência [git semântico](https://www.geekhunter.com/pt/blog/o-que-e-commit-e-como-usar-commits-semanticos/) ou uma mensagem **breve** em **português** que resumo as atualziações feitas.

## Organização do diretório

O diretório de projeto é  dividido nas pastas:
- rtl: Arquivos verilog do projeto RTL.
- tb: Arquivos de testbench e do ambiente de verificação.
- docs: documentação e diagramas.
- scripts: Scripts de simulação e sintese.
- build: Pasta destino dos arquivos de simulação e sintese. 
 
## Proposta de Arquitetura
Na imagem abaixo apresentamos a proposta de arquitetura para a solução. Um núcleo **RV32I** para o controle do sistema em arquitetura **Havard**, Um memória **RAM Dual port** acessada pelo bloco **memory_front_end** que encapsula o acesso para o núcleo RISCV e ao DMA à memória e o acesso do núcleo RISCV para o DMA, O DMA faz toda interface com o coprocessador tanto para configuração como para transferência de dados, o coprocessador de matriz sistólica realiza as operações de multiplicação de matrizes armazenadas na memória.

<img width="600" height="400" alt="Concepção projeto orientado-Página-5" src="https://github.com/user-attachments/assets/d9d5905d-8622-4d7f-a499-25e07b7bd530" />

### Fluxo de operação
A Operação do sistema foi elaborada para seguir o fluxo presenteno diagrama a seguir.
<br>
<br>
<img width="442" height="642" alt="systolic array-Fluxo" src="https://github.com/user-attachments/assets/0e07c8a8-49b2-421c-b1c0-f97bf7d0a0dd" />
<br>
<br>
<br>
<br>
O núcleo RV32I implementa um pipeline clássico de 5 estágios:{*Fetch*,*Decode*,*Execute*,*Memory access*,*write back*} com o recurso de **fowarding** para resolução de conflitos. São utilizados alguns registradores da especificação privilegiada para implementar a geração e controle de interrupções no processador.
<br>
<br>
<img width="800" height="600" alt="processador_rv32I-diagrama de blocos" src="https://github.com/user-attachments/assets/e3dd3f9b-117c-4267-acb6-bb554d72a9e8" />
<br>
<br>
<br>
A matriz sistólica é encapsulada no coprocessador que mantém a unidade de controle para requisição dos dados e controle da operação, todo acesso aos registradores e aos dados do coprocessador é feito a partir do DMA 
<br>
<br>
<br>
<img width="451" height="450" alt="systolic array-micro-arquitetura drawio" src="https://github.com/user-attachments/assets/8641e773-51d6-4727-854f-28f04dd38f50" />

# FrenchDiag iOS 3.2.25

Atualização nativa a partir do catálogo e da versão Android 3.2.25 (código 115).

## Correções de comunicação

- Descoberta OBD-II une as listas de todas as centrais que responderem.
- Respostas com cabeçalhos CAN de 11/29 bits, DLC opcional, ISO-TP e numeração ELM.
- Todos os sensores do catálogo OBD-II permanecem acessíveis; o app não inventa dados de sensores não suportados. A lista anunciada não elimina sensores que respondam à consulta direta.
- Perfil manual tenta uma identificação opcional. Ausência de identificação não encerra automaticamente a sessão nem substitui a ECU escolhida. Identificação positiva incompatível continua bloqueando operações.
- Timeout opcional interrompe a consulta e aguarda novo prompt antes da próxima. Se o prompt não puder ser recuperado, a conexão é encerrada com erro explícito.
- Fila serial justa para os parâmetros visíveis, com prioridade para alarmes, gráficos e gravação completa; TPMS consulta somente em sua tela.
- BLE escolhe um par UART após descobrir todos os serviços; fragmentação por MTU e controle de fluxo.
- Últimas leituras e seus horários são mantidos na desconexão, sem gerar novos valores ou alarmes a partir delas. Reconexão automática opcional com espera progressiva.

## Interface e recursos

- Ordem: Painel, Cluster, Diagnóstico, Oficina e Registros; Configurações separada.
- Dock Expressive padrão, Clássica e ColorOS; atalhos ordenáveis/removíveis, sem substitutos; prévia nas configurações. Material nativo do iOS, Liquid Glass no iOS 26+.
- Introdução animada e guia por ordem da dock. Redução de movimento e opção de desempenho visual.
- Painel com valores em destaque, nomes amigáveis, identificação original e explicações nos detalhes.
- Cluster com manômetros, valores digitais, mínimo/máximo soltos, grade, arraste, tamanho, desfazer e restauração parcial. Posições independentes em retrato e paisagem.
- Correção de avanço unificada e pressão relativa somente com atmosfera medida; dados originais da ECU preservados no CSV.
- Gráficos solicitado × medido quando os dois sensores existem.
- Cartão de gravação neutro, duração, amostras, intervalo, escopo e marcação de eventos no CSV.
- Busca de sessões, notas, importação/exportação CSV, comparação de sessões, relatórios antes/depois, procedimentos existentes do perfil, viagens e mapa.
- Fotografia de fundo com escurecimento ajustável, ícones SF Symbols nativos e cor de destaque.
- Catálogo atual do Android sincronizado: 80 perfis PSA, TPMS e OBD-II, 356 rotinas e descrições de falhas/ajuda.

## Limites desta entrega

Esta é uma adaptação nativa, não uma declaração de paridade integral com todo o código Android. Ainda não portados: widgets Android (exigem implementação WidgetKit e provisionamento próprios no iOS), Android Auto/CarPlay, estilos avançados de manômetro RS/imagens/força G, gatilhos de gravação com buffer e importação de layouts Android. As bibliotecas Android Vitro/Haze não executam no iPhone; a dock usa o material nativo.

Bluetooth SPP clássico não é BLE e não passa a funcionar por atualização do aplicativo. Wi-Fi e BLE dependem do adaptador e das permissões do iOS. O sistema pode suspender comunicação Wi-Fi em segundo plano. Não há promessa de comunicação permanente com a tela bloqueada.

## Validação

A compilação executa os testes XCTest de decodificação, catálogo, roteamento, CSV, identificação manual e recuperação opcional, além da navegação em simulador. Aprovação em simulador não substitui teste físico com o veículo e o scanner do usuário.

O IPA é unsigned, arm64, para assinatura pessoal antes de instalar. Não é uma publicação na App Store ou TestFlight.

## Layout compacto iOS
Cabeçalho único com nome completo, conexão e ações compactas; cartões densos com altura mínima de 46 pt, barras mais finas, unidades no mesmo texto do valor e sinalização de leitura antiga. Até 14 colunas no editor. Em Temas e navegação, cabeçalho, barra de status e dock podem ser ocultados separadamente no Painel e Cluster. Tela cheia por botão ou toque no espaço vazio do Painel; Mostrar barras restaura os controles. Preferências e transporte OBD existentes são preservados.

## 3.2.28 — comparação com Android 3.2.27
- Identidade visual: arte launcher_0_d original (vetor Android com gradientes), rasterizada sem transparência para iOS, sem velocímetro substituto. Versão e build reais nas configurações e no nome do IPA.
- Cabeçalho próprio fora da barra de navegação, com quebra para duas linhas em largura reduzida.
- Gestos: Android PanelUi.kt usa toque simples para barras e duplo para editar; iOS reproduz estes gestos de forma exclusiva; gráfico no editor e menu de contexto. Cluster: toque simples alterna barras, pressionar seleciona edição. Registros: pressionar alterna gravação CSV.
- Dock Fotos como padrão de novas instalações; seleção existente preservada.
- Não portada integralmente: estilos RS/ponteiros personalizados/G, importação/exportação de layout Cluster, backups Google Drive, opções detalhadas de opacidade e modos de barra, shiftlight junto à câmera, edge DTC, widgets e CarPlay. OBD, alarmes, gravação e perfis anteriores preservados. Android Auto, Haze/Vitro e Bluetooth SPP não são diretamente portáveis.

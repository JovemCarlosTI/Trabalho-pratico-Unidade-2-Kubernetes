# Jogo de Adivinhação com Flask

Este é um simples jogo de adivinhação desenvolvido utilizando o framework Flask. O jogador deve adivinhar uma senha criada aleatoriamente, e o sistema fornecerá feedback sobre o número de letras corretas e suas respectivas posições.

## Execução no Kubernetes (K3D)

A aplicação é instalada pelo Helm Chart em [`k8s/guess-game`](k8s/guess-game). O frontend é acessado diretamente por uma porta local encaminhada para o Service do frontend; o nginx encaminha as chamadas `/api` para o backend dentro do cluster. Não é necessário instalar Ingress.

### Começando do zero: VM do curso

1. No computador hospedeiro, baixe [`iec-containers.zip`](https://storage.googleapis.com/iec-containers-orquestration/iec-containers.zip) e extraia o conteúdo. Mantenha juntos os arquivos `.ovf`, `.vmdk`, `.iso` e `.mf`; eles não devem ser enviados ao Git. Neste repositório, `iec-containers/` já está no `.gitignore`.
2. Instale/abra o VMware Workstation e importe `cursopuc-new.ovf` (menu **File > Open**). O arquivo `.ovf` fica dentro da pasta extraída; não abra o `.vmdk` diretamente. A VM foi configurada com 2 vCPUs, 4 GiB de RAM e rede NAT. Se o hospedeiro tiver recursos disponíveis, aumente a memória da VM caso o cluster fique sem recursos.
3. Inicie a VM. O arquivo OVF não informa usuário ou senha; consulte o material da disciplina ou o professor para obter as credenciais. Depois do login, abra um terminal **dentro da VM**. O K3D e o `kubectl` precisam ser usados nesse terminal, pois o cluster e seu kubeconfig ficam dentro da VM.
4. Confirme que as ferramentas existem:

   ```bash
   docker info
   k3d version
   kubectl version --client
   helm version
   ```

5. Verifique se a VM já tem um cluster do curso ativo:

   ```bash
   k3d cluster list
   kubectl get nodes
   ```

   Se `kubectl get nodes` mostrar nós `Ready`, use esse cluster e **não crie outro**. Se ainda não houver cluster, crie um K3D de nó único:

   ```bash
   k3d cluster create guess-game
   kubectl config use-context k3d-guess-game
   kubectl get nodes
   ```

   Para o HPA funcionar, confirme também as métricas:

   ```bash
   kubectl -n kube-system rollout status deployment/metrics-server --timeout=120s
   kubectl top nodes
   ```

6. O diretório do projeto no computador hospedeiro não aparece automaticamente dentro da VM. Envie primeiro ao repositório Git a versão que contém o Chart e, no terminal da VM, clone o repositório da entrega:

   ```bash
   git clone https://github.com/fams/guess_game.git
   cd guess_game
   ```

   Se a entrega estiver em outro endereço, use a URL desse repositório. Se ainda não enviou as alterações ao remoto, transfira o projeto à VM por uma pasta compartilhada antes de continuar.

### Componentes

- **Frontend**: imagem nginx com a aplicação React compilada; `guess-game-frontend` é um Service ClusterIP.
- **Backend**: API Flask no Deployment `guess-game-backend`, exposta internamente pelo Service `guess-game-backend`.
- **HPA**: `autoscaling/v2` escala somente o backend de 1 a 5 réplicas quando o uso médio de CPU excede 70% do solicitado. O cluster precisa disponibilizar a API de métricas (metrics-server).
- **PostgreSQL**: Deployment de uma réplica, Service interno, Secret para a senha e PVC de 1 Gi para persistência. O PVC usa a StorageClass padrão do cluster.
- **Helm**: cria todos os recursos acima no namespace escolhido.

### 1. Preparar o K3D e o Helm

Os passos acima preparam a VM e o cluster do curso. Como alternativa, em uma máquina com Docker, K3D, kubectl e Helm 3 ([instalação oficial do Helm](https://helm.sh/docs/intro/install/)), crie um cluster local:

```bash
k3d cluster create guess-game
kubectl config use-context k3d-guess-game
```

Confirme o acesso antes de continuar:

```bash
kubectl get nodes
kubectl -n kube-system rollout status deployment/metrics-server --timeout=120s
kubectl top nodes
```

O comando `kubectl top nodes` confirma que a API de métricas necessária ao HPA está disponível.

### 2. Construir e publicar as imagens no seu Docker Hub

As imagens devem estar públicas no Docker Hub do aluno antes da instalação. Substitua `SEU_USUARIO` pelo seu namespace e publique as imagens:

```bash
docker build -f k8s/docker/backend.Dockerfile \
  -t docker.io/SEU_USUARIO/guess-game-backend:1.0.0 .
docker build -f k8s/docker/frontend.Dockerfile \
  -t docker.io/SEU_USUARIO/guess-game-frontend:1.0.0 ./frontend

docker login
docker push docker.io/SEU_USUARIO/guess-game-backend:1.0.0
docker push docker.io/SEU_USUARIO/guess-game-frontend:1.0.0
```

O build do frontend define `/api` como URL da API. Em execução, o nginx encaminha esse caminho para o Service do backend, sem expor a API diretamente ao navegador.

### 3. Configurar imagens e senha do banco

Crie um arquivo local de valores, ignorado pelo Git:

```bash
cp k8s/guess-game/values.yaml k8s/guess-game/values.local.yaml
```

Edite `k8s/guess-game/values.local.yaml` e configure os repositórios e uma senha para PostgreSQL:

```yaml
images:
  backend:
    repository: docker.io/SEU_USUARIO/guess-game-backend
    tag: "1.0.0"
  frontend:
    repository: docker.io/SEU_USUARIO/guess-game-frontend
    tag: "1.0.0"

postgres:
  password: "defina-uma-senha"
```

Não publique esse arquivo nem a senha no repositório.

### 4. Instalar e acessar

```bash
helm upgrade --install guess-game ./k8s/guess-game \
  --namespace guess-game --create-namespace \
  -f k8s/guess-game/values.local.yaml

kubectl -n guess-game wait --for=condition=available deployment --all --timeout=180s
kubectl -n guess-game get pods,services,hpa,pvc
kubectl -n guess-game port-forward service/guess-game-frontend 8080:80
```

Mantenha o último comando ativo. Se o navegador estiver dentro da VM, abra <http://localhost:8080>. Crie um jogo e use o ID gerado na tela “Breaker”. O port-forward encaminha somente o frontend; as chamadas ao backend seguem pelo proxy nginx e pela rede interna do cluster.

Para abrir no navegador do computador hospedeiro, configure a placa de rede da VM como **Bridged/Bridge** e descubra o IP da VM com `hostname -I`. Inicie o encaminhamento aceitando conexões pela rede:

```bash
kubectl -n guess-game port-forward --address 0.0.0.0 service/guess-game-frontend 8080:80
```

No hospedeiro, acesse `http://IP_DA_VM:8080`. Use essa opção somente em uma rede confiável; `0.0.0.0` permite conexões de outros dispositivos alcançáveis na rede local.

Para conferir o autoscaling:

```bash
kubectl -n guess-game get hpa
kubectl -n guess-game describe hpa guess-game-backend
```

O HPA pode levar alguns minutos para exibir métricas. Se `kubectl top nodes` não funcionar, instale/habilite o metrics-server no cluster antes de avaliar o autoscaling.

Para remover os recursos do Helm, sem apagar o conteúdo persistido no volume:

```bash
helm uninstall guess-game --namespace guess-game
```

O PVC do PostgreSQL é mantido após a desinstalação para evitar perda acidental dos jogos. Para apagar também os dados, remova-o explicitamente:

```bash
kubectl delete pvc guess-game-postgres --namespace guess-game
```

## Funcionalidades

- Criação de um novo jogo com uma senha fornecida pelo usuário.
- Adivinhe a senha e receba feedback se as letras estão corretas e/ou em posições corretas.
- As senhas são armazenadas  utilizando base64.
- As adivinhações incorretas retornam uma mensagem com dicas.
  
## Requisitos

- Python 3.8+ - 3.12
- Flask
- Um banco de dados local (ou um mecanismo de armazenamento configurado em `current_app.db`)
- node 18.17.0

## Instalação

1. Clone o repositório:

   ```bash
   git clone https://github.com/fams/guess_game.git
   cd guess_game
   ```

2. Crie um ambiente virtual e ative-o:

   ```bash
   python3 -m venv venv
   source venv/bin/activate  # Linux/Mac
   venv\Scripts\activate  # Windows
   ```

3. Instale as dependências:

   ```bash
   pip install -r requirements.txt
   ```

4. Configure o banco de dados com as variáveis de ambiente no arquivo start-backend.sh
    1. Para sqlite

        ```bash
            export FLASK_APP="run.py"
            export FLASK_DB_TYPE="sqlite"            # Use SQLITE
            export FLASK_DB_PATH="caminho/db.sqlite" # caminho do banco
        ```

    2. Para Postgres

        ```bash
            export FLASK_APP="run.py"
            export FLASK_DB_TYPE="postgres"       # Use postgres
            export FLASK_DB_USER="postgres"       # Usuário do banco
            export FLASK_DB_NAME="postgres"       # Nome do Banco
            export FLASK_DB_PASSWORD="secretpass" # Senha do banco
            export FLASK_DB_HOST="localhost"      # Hostname
            export FLASK_DB_PORT="5432"           # Porta
        ```

    3. Para DynamoDB

        ```bash
        export FLASK_APP="run.py"
        export FLASK_DB_TYPE="dynamodb"       # Use postgres
        export AWS_DEFAULT_REGION="us-east-1" # AWS region
        export AWS_ACCESS_KEY_ID="FAKEACCESSKEY123456" 
        export AWS_SECRET_ACCESS_KEY="FakeSecretAccessKey987654321"
        export AWS_SESSION_TOKEN="FakeSessionTokenABCDEFGHIJKLMNOPQRSTUVXYZ1234567890"
        ```

5. Execute o backend

   ```bash
   ./start-backend.sh &
   ```

6. Cuidado! verifique se o seu linux está lendo o arquivo .sh com fim de linha do windows CRLF. Para verificar utilize o vim -b start-backend.sh

## Frontend
No diretorio de frontend

1. Instale o node com o nvm. Se não tiver o nvm instalado, siga o [tutorial](https://github.com/nvm-sh/nvm?tab=readme-ov-file#installing-and-updating)

    ```bash
    nvm install 18.17.0
    nvm use 18.17.0
    # Habilite o yarn
    corepack enable
    ```

2. Instale as dependências do node com o npm:

    ```bash
    npm install
    ```

3. Exporte a url onde está executando o backend e execute o backend.

   ```bash
    export REACT_APP_BACKEND_URL=http://localhost:5000
    yarn start
   ```

## Como Jogar

### 1. Criar um novo jogo

Acesse a url do frontend http://localhost:3000

Digite uma frase secreta

Envie

Salve o game-id


### 2. Adivinhar a senha

Acesse a url do frontend http://localhost:3000

Vá para o endponint breaker

entre com o game_id que foi gerado pelo Creator

Tente adivinhar

## Estrutura do Código

### Rotas:

- **`/create`**: Cria um novo jogo. Armazena a senha codificada em base64 e retorna um `game_id`.
- **`/guess/<game_id>`**: Permite ao usuário adivinhar a senha. Compara a adivinhação com a senha armazenada e retorna o resultado.

### Classes Importantes:

- **`Guess`**: Classe responsável por gerenciar a lógica de comparação entre a senha e a tentativa do jogador.
- **`WrongAttempt`**: Exceção personalizada que é levantada quando a tentativa está incorreta.



## Melhorias Futuras

- Implementar autenticação de usuário para salvar e carregar jogos.
- Adicionar limite de tentativas.
- Melhorar a interface de feedback para as tentativas de adivinhação.

## Licença

Este projeto está licenciado sob a [MIT License](LICENSE).


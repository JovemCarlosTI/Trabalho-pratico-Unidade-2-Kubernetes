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

6. Na VM do curso, abra um terminal e clone o repositório da entrega:

   ```bash
   git clone https://github.com/JovemCarlosTI/Trabalho-pratico-Unidade-2-Kubernetes.git
   cd Trabalho-pratico-Unidade-2-Kubernetes
   ```

### Componentes

- **Frontend**: imagem nginx com a aplicação React compilada; `guess-game-frontend` é um Service ClusterIP.
- **Backend**: API Flask no Deployment `guess-game-backend`, exposta internamente pelo Service `guess-game-backend`.
- **HPA**: `autoscaling/v2` escala somente o backend de 1 a 5 réplicas quando o uso médio de CPU excede 70% do solicitado. O cluster precisa disponibilizar a API de métricas (metrics-server).
- **PostgreSQL**: Deployment de uma réplica, Service interno, Secret para a senha e PVC de 1 Gi para persistência. O PVC usa a StorageClass padrão do cluster.
- **Helm**: cria todos os recursos acima no namespace escolhido.

### Decisões de configuração

- **Acesso ao frontend**: o Service usa `ClusterIP`, evitando expor uma porta permanente do cluster. O `kubectl port-forward` abre o acesso temporariamente na porta 8080 da VM e atende ao uso em uma avaliação local, sem instalar Ingress Controller ou configurar NodePort.
- **Comunicação entre frontend e backend**: o navegador acessa apenas o frontend. O nginx encaminha `/api` ao Service interno do backend, mantendo a API fora do acesso direto externo e permitindo que o frontend continue encontrando o backend dentro do cluster.
- **Autoscaling**: o HPA escala o backend conforme o uso de CPU, entre 1 e 5 réplicas. O `metrics-server` fornece as métricas, e os `requests` de CPU do backend servem de referência para o alvo de 70%.
- **Persistência do banco**: o PostgreSQL usa um PVC para preservar os dados ao reiniciar ou recriar o Pod. Foi configurado com uma réplica para o ambiente de atividade; isso não oferece alta disponibilidade.
- **Helm e K3D**: o Helm reúne os recursos em um Chart instalável em um namespace, e o K3D permite executá-los no cluster da VM do curso sem exigir um cluster externo.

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

### 2. Imagens da aplicação

O Chart já referencia as imagens públicas do aluno no Docker Hub: [backend](https://hub.docker.com/repository/docker/jovemcarlos/guess-game-backend/general) e [frontend](https://hub.docker.com/repository/docker/jovemcarlos/guess-game-frontend/general), ambas na tag `1.0.0`. Quem seguir estas instruções **não precisa construir nem publicar imagens**. O build publicado do frontend define `/api` como URL da API; em execução, o nginx encaminha esse caminho para o Service do backend, sem expor a API diretamente ao navegador.

### 3. Configurar a senha do banco

Crie um arquivo local de valores, ignorado pelo Git:

```bash
cp k8s/guess-game/values.yaml k8s/guess-game/values.local.yaml
```

Edite `k8s/guess-game/values.local.yaml` e defina uma senha para PostgreSQL. As referências às imagens já vêm do `values.yaml`; não é necessário alterá-las.

```yaml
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
  
## Estrutura do Código

### Rotas:

- **`/create`**: Cria um novo jogo. Armazena a senha codificada em base64 e retorna um `game_id`.
- **`/guess/<game_id>`**: Permite ao usuário adivinhar a senha. Compara a adivinhação com a senha armazenada e retorna o resultado.

### Classes Importantes:

- **`Guess`**: Classe responsável por gerenciar a lógica de comparação entre a senha e a tentativa do jogador.
- **`WrongAttempt`**: Exceção personalizada que é levantada quando a tentativa está incorreta.


## Licença

Este projeto está licenciado sob a [MIT License](LICENSE).


IMAGE := lean-lambda:local
# Target architecture, with the names that Lambda uses: x86_64 or arm64.
ARCH := x86_64
PLATFORM_x86_64 := linux/amd64
PLATFORM_arm64 := linux/arm64
PLATFORM := $(PLATFORM_$(ARCH))
ifeq ($(PLATFORM),)
$(error ARCH must be x86_64 or arm64, not "$(ARCH)")
endif
INFRA := examples
CDK_WORKSPACES = $(if $(CDK_PROJECT),--workspace=$(CDK_PROJECT),--workspaces)
CDK_DEPLOY_WORKSPACE = --workspace=$(or $(CDK_PROJECT),hello-world)
SITE := website

.PHONY: help consumer-test bench-test template-test template-synth build unit proofs integration test image rie run invoke invoke-aws synth check cdk-install cdk-build bootstrap deploy destroy format lint lint-cdk site-install site-dev site-build site-serve

help: ## List commands (run from the repository root).
	@awk -F ':.*## ' '/^[a-z-]+:.*## / {printf "  %-14s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

build: ## Compile the library and native sample executables.
	lake build --wfail

unit: ## Run the Lean unit tests.
	lake build --wfail unit && lake exe unit

proofs: build ## Check the lifecycle theorems and their axiom dependencies.
	lake env lean -Dlinter.all=true -Dlinter.missingDocs=false -DwarningAsError=true tests/Proofs.lean

integration: build ## Exercise the native executable against a local mock Runtime API.
	python3 tests/integration.py

consumer-test: ## Build a dependent project that has modules of its own.
	./scripts/consumer-test.sh

bench-test: ## Check the AWS measurement script against a fake CLI (no AWS access).
	python3 tests/bench.py

test: unit proofs integration consumer-test bench-test ## Build and run the Lean, proof and mock HTTP checks.

image: ## Build the Lambda image (ARCH=x86_64 or arm64).
	docker build --platform $(PLATFORM) --provenance=false -f docker/Dockerfile -t $(IMAGE) .

rie: image ## Build the image and check warm reuse and a 6 MiB event under a 256 MiB limit.
	./scripts/rie-test.sh $(IMAGE)

template-test: ## Build the consumer template against this checkout and invoke it.
	./scripts/template-test.sh $(PLATFORM)

run: image ## Start the local emulator on port 9000 (Ctrl-C to stop).
	docker run --rm --platform $(PLATFORM) -p 127.0.0.1:9000:8080 $(IMAGE)

invoke: ## Send the sample event to the running local emulator.
	@curl -fsS -H 'Content-Type: application/json' -d '{"name":"Lean"}' http://127.0.0.1:9000/2015-03-31/functions/function/invocations
	@echo

invoke-aws: ## Invoke the deployed function with the sample event (requires AWS credentials).
	@fn=$$(aws cloudformation describe-stacks --stack-name LeanLambda \
	  --query "Stacks[0].Outputs[?OutputKey=='FunctionName'].OutputValue | [0]" --output text) && \
	out=$$(mktemp) && \
	aws lambda invoke --function-name "$$fn" --cli-binary-format raw-in-base64-out \
	  --payload '{"name":"Lean"}' "$$out" && cat "$$out" && echo && rm -f "$$out"

cdk-install: ## Install the locked CDK dependencies.
	cd $(INFRA) && npm ci

cdk-build: cdk-install ## Compile all CDK projects (or CDK_PROJECT).
	cd $(INFRA) && npm run build $(CDK_WORKSPACES)

synth: cdk-build ## Generate CloudFormation templates locally (or select CDK_PROJECT).
	cd $(INFRA) && npm run synth $(CDK_WORKSPACES) -- -c arch=$(ARCH) --no-lookups --quiet

format: cdk-install ## Format CDK TypeScript and JSON files.
	cd $(INFRA) && npm run format

lint-cdk: cdk-install ## Check CDK formatting, imports and lint rules.
	cd $(INFRA) && npm run lint

lint: proofs unit lint-cdk ## Run Lean linters and Biome checks.

site-install: ## Install the locked Docusaurus dependencies.
	cd $(SITE) && npm ci

site-dev: site-install ## Start the Docusaurus development server.
	cd $(SITE) && npm start

site-build: site-install ## Build the static GitHub Pages site.
	cd $(SITE) && npm run build

site-serve: site-build ## Serve the production site locally.
	cd $(SITE) && npm run serve

check: test rie template-test lint-cdk synth template-synth ## Run all local checks used by CI.

template-synth: ## Synthesize the consumer template CDK app.
	cd examples/template/infra && npm ci && npm run build && npm run synth -- -c arch=$(ARCH) --quiet

bootstrap: cdk-install ## Create CDK resources in AWS (requires CDK_ENV=aws://ACCOUNT_ID/REGION).
	@test -n "$$CDK_ENV" || { echo "Set CDK_ENV=aws://ACCOUNT_ID/REGION" >&2; exit 1; }
	cd $(INFRA) && npm exec $(CDK_DEPLOY_WORKSPACE) -- cdk bootstrap "$$CDK_ENV"

deploy: cdk-install ## Deploy CDK_PROJECT to AWS (defaults to hello-world on x86_64).
	cd $(INFRA) && npm run build $(CDK_DEPLOY_WORKSPACE)
	cd $(INFRA) && BUILDX_NO_DEFAULT_ATTESTATIONS=1 npm run deploy $(CDK_DEPLOY_WORKSPACE) -- -c arch=$(ARCH)

destroy: cdk-install ## Destroy the deployed CDK_PROJECT (defaults to hello-world).
	cd $(INFRA) && npm run build $(CDK_DEPLOY_WORKSPACE)
	cd $(INFRA) && npm run destroy $(CDK_DEPLOY_WORKSPACE)

# [2.0.0](https://github.com/automining-br/template-saas/compare/v1.2.1...v2.0.0) (2026-03-04)


### Features

* auto-generate admin user password and remove forced password change ([763b06d](https://github.com/automining-br/template-saas/commit/763b06d0d05227aa090890af055caebd5843fac0))


### BREAKING CHANGES

* TF_VAR_admin_temporary_password renamed to TF_VAR_admin_password

## [1.2.1](https://github.com/automining-br/template-saas/compare/v1.2.0...v1.2.1) (2026-03-04)


### Bug Fixes

* **deps:** bump submodules to latest upstream main ([2262c5c](https://github.com/automining-br/template-saas/commit/2262c5cb5f5335011e305337349064fd7d0922f1))

# [1.2.0](https://github.com/automining-br/template-saas/compare/v1.1.0...v1.2.0) (2026-03-03)


### Bug Fixes

* **ci:** add SAAS_ prefix to all secret references to avoid org-level naming conflicts ([4539025](https://github.com/automining-br/template-saas/commit/453902508cd9df1ef7e83504235002eccf309611))
* **ci:** pass ORAS credentials via env vars to avoid shell interpolation of special chars ([874bdd7](https://github.com/automining-br/template-saas/commit/874bdd7e91bfadf1ed331ce4bd9950df6ad3a888))
* hardcode org to automining-br, simplify init to --prefix only ([ae7316b](https://github.com/automining-br/template-saas/commit/ae7316be9fca702badf14c60711aba30d4085770))
* init-project.sh also updates package-lock.json (template-saas → monorepo name) ([a7526eb](https://github.com/automining-br/template-saas/commit/a7526ebadd42d8f6e8e8904793904f3941789f66))
* init-project.sh cleans up README template sections after init ([d1a00b3](https://github.com/automining-br/template-saas/commit/d1a00b3c8d8a7684901f499cd6bfef878dbfc863))
* remove all remaining orex references from template ([2ca2588](https://github.com/automining-br/template-saas/commit/2ca25887392ea7b1902e6b57389ba7fab28d0767))
* sed patterns now match template-app-*/template-saas-* strings ([7d7816e](https://github.com/automining-br/template-saas/commit/7d7816e1f482035a0c91d00474bc1add755a194b))
* update submodule refs to de-branded commits + checkout main in init ([dff27ae](https://github.com/automining-br/template-saas/commit/dff27ae12ac5e252991b173650a26135f77f9ae9))


### Features

* add Step 8 — submodule-internal replacement at init time ([c58b848](https://github.com/automining-br/template-saas/commit/c58b848ddf4cc6d25df5d4c8da02ec8f4f0c727b))
* convert to template-saas with init-project.sh bootstrap ([1696f65](https://github.com/automining-br/template-saas/commit/1696f6576abcf255a3de5f8158b6a924f514e6b1))

# Changelog

All notable changes to this project will be documented in this file.

This project uses [Conventional Commits](https://www.conventionalcommits.org/) and [semantic-release](https://github.com/semantic-release/semantic-release).

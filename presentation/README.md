# Pre-sales presentation

Two editions of the same deck, for presenting this lab in a Vault Enterprise pre-sales meeting:

- `vault-enterprise-icp-brasil-demo.pptx`: English
- `vault-enterprise-icp-brasil-demo.pt-BR.pptx`: Brazilian Portuguese

Both have speaker notes. The deck uses IBM Carbon colours, IBM Plex Sans and Mono, and Carbon icons. Install IBM Plex on the presenting machine, or PowerPoint will substitute another font. The IBM logo is not included: add the official artwork to the title and closing slides.

## Rebuild

The decks are generated. Edit `build.js` or the translations, not the `.pptx` files.

```bash
cd presentation
npm install
npm run build        # both languages
node build.js pt-BR  # one language: en or pt-BR
```

Slide text is written in English in `build.js`. `i18n/pt-BR.json` maps each English string to its Portuguese translation, and the build stops if a string has no translation. After changing slide text, list the strings that need translating:

```bash
node build.js --collect pt-BR
```

The architecture slide uses `../assets/architecture-podman.svg`, so regenerate the diagrams first if the lab changes. Portuguese text runs longer than English: check the Portuguese deck for wrapped titles and overflowing boxes after editing.

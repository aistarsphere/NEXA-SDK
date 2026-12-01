# interaction/v1 golden files (vendored)

Copied verbatim from the platform contract `contracts/interaction/v1/` of
the Star Sphere Engine, commit `e33936f` (the deployed Draft 9; contract §15). Before Draft 9 these files
came from commit `6a607ec`; the Draft 1-8 fixtures and all four vectors are byte-identical in both.

- `fixtures/valid/*.json`, `fixtures/invalid/*.json`, `fixtures/manifest.json`: golden documents
- `vectors/{locale,values,lifecycle,binding}.json`: test vectors
- `interaction.schema.json`: JSON Schema (reference only; it describes provider documents AND the client view)

The fixtures are PROVIDER documents. The SDK receives VIEWS: an `invoke` action without `tool` / `arguments`, and
`page.next` as `{}`. The contract test derives the view shape from each fixture and parses both.

Do not edit these files by hand. To update, copy the contract directory again and change the commit above;
the platform's CHANGELOG lists every change to a fixture or vector.

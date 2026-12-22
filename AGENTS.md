# Repository instructions

- Follow SPEC.md and record assumptions in docs/cleaning_decisions.md.
- Keep DataFrame transformations in src/ and orchestration in notebooks_src/.
- Target Databricks Free Edition serverless. Avoid RDDs, caching, and cluster configuration.
- Never inspect, print, or commit the source dataset.
- Write Delta tables in overwrite mode. Regenerate notebooks after editing their sources.
- Run pytest with synthetic local Spark data.

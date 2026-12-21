# Monitorial Snowflake Data Governance Project Changelog

**This changelog is for the Monitorial Snowflake Data Governance Project. It includes all changes made to the project, including new features, bug fixes, and other improvements.*

## Version 1.0.6 (2026-12-21)
- Fixed `apply_tags`, `apply_aggregation_policies`, `apply_projection_policies`, and `apply_row_access_policy` building a malformed `.SCHEMA` lookup (missing database component) when `model.database` is null -- e.g. a downstream project's own `generate_database_name` override omits the database for some models so compiled refs stay self-contained within whichever database they're cloned into. The malformed lookup caused `policy_references`/`tag_references_all_columns` to silently find nothing, so tags and policies were never detected as already applied (and could be re-applied or left unmanaged) on those models. Added a shared `get_model_schema_full` macro (`macros/shared/get_model_schema_full.sql`) that falls back to `target.database` when `model.database` is null, since that's where the model actually resolves when no database is specified, and switched all four `apply_*` macros to use it
- Added regression coverage for the fix: `integration_tests/macros/assert_get_model_schema_full.sql`, run via `dbt run-operation assert_get_model_schema_full` in CI, asserts `get_model_schema_full` falls back to `target.database` for a fake model with a null `database` attribute, and still uses the explicit database when one is set. A real model with a null `model.database` can't be exercised through `dbt build`: dbt's own schema-cache warm-up lists schemas per distinct database across every node in the run and fails with "Database error while listing schemas in database "None"" as soon as any node's database is null, regardless of whether this fix is correct, so the macro is asserted directly instead

## Version 1.0.5 (2026-12-04)
- Fixed `apply_row_access_policy` and `apply_aggregation_policies` comparing against policies regardless of which database/schema they actually live in: existing-policy lookups are now scoped to the configured `data_governance_database`/`policy_store` location (mirroring the existing tag behavior), so a same-named policy left behind in an unrelated database is no longer mistaken for the current one. `apply_projection_policies` did not need this fix — it always re-applies with `FORCE` and never compares by name/location, and `UNSET PROJECTION POLICY` has no name/location argument, so it was never susceptible to this issue
- Added an opt-in `previous_policy_locations` var — a list of `{database, schema}` pairs — so that once a row access or aggregation policy is (re-)applied at the current location, a same-named policy is also dropped from any declared previous location, mirroring `previous_tag_locations` for tags. The cleanup runs *before* adding/replacing the current-location policy, since Snowflake allows only one row access policy and only one aggregation policy per table/view — a stale policy at a previous location must be dropped first or the add would fail. Cleanup now also removes **any** policy at a declared previous location regardless of its name or whether a policy is currently desired at all, so a renamed or removed policy doesn't get permanently stranded there and block future adds
- Catalog-sourced identifiers (policy name, database, schema, entity-key columns) used when dropping a stale previous-location policy are now quote-escaped before being interpolated into DDL
- **Behavior change**: `add_row_access_policy`, `drop_row_access_policy`, `add_aggregation_policy`, `drop_aggregation_policy`, and the new previous-location cleanup now raise a compiler error and fail the `dbt run`/`dbt build` when the underlying `ALTER` statement is unsuccessful, instead of only logging an `ERROR` line and continuing. Previously a failed policy attach/detach could leave a model unprotected or in an inconsistent state while `dbt` still reported success
- Added integration test coverage for the above: two new incremental test models (`test_row_access_policy_cleanup_model`, `test_aggregation_policy_cleanup_model`), a `setup_stale_policy_locations` run-operation that simulates a pre-migration policy attachment in the schema declared by `previous_policy_locations`, and two new data tests asserting the stale policy is removed and the *specific* expected policy (name + columns/entity key) is attached at the current location. That previous-location schema is a stable, pre-provisioned test fixture (documented alongside the other required tags/policies in `setup_governance_objects`) rather than something CI creates or `CASCADE`-drops per run — safe to share across parallel CI matrix legs, since one policy object can be attached to many tables at once, and it avoids needing a broad `CREATE SCHEMA` grant on the governance database. CI now runs a second `dbt build` pass between those steps
- Fixed a CI failure where the `previous_policy_locations` test default (a Jinja `env_var()` call nested inside a list-of-dict project var) didn't render on the dbt engine used in CI, leaking literal unrendered text into compiled test SQL. It's now a plain literal YAML default
- Added a third CI matrix leg testing against dbt 2.x (the Fusion engine), alongside the existing dbt 1.9.x/1.10.x (classic dbt-core) legs, which are now pinned to `dbt-core` explicitly (not just `dbt-snowflake`) so they test the intended engine

## Version 1.0.4 (2026-11-22)
- Follow-up to the 1.0.3 false-`ERROR`-logging fix: `result['response']['code'] == "SUCCESS"` still false-flagged successful `SET`/`UNSET TAG`/`POLICY` statements in some execution environments, where the `code` value or the response's shape (object vs. dict vs. list-wrapped) differs in ways a strict equality check doesn't tolerate (e.g. stray case/whitespace). Added a shared `is_statement_success` macro (`macros/shared/is_statement_success.sql`) that normalizes the response before comparing, and switched `set_column_tag_value` (including the stale-tag cleanup branch), `add_aggregation_policy`, `drop_aggregation_policy`, `set_column_projection_policy`, `unset_column_projection_policy`, `add_row_access_policy`, and `drop_row_access_policy` to use it

## Version 1.0.3 (2026-11-11)
- Fixed `apply_tags`/`set_column_tag_value` not removing tags left behind after moving the tag store to a new `data_governance_database`/`tag_store`: added an opt-in `previous_tag_locations` var — a list of `{database, schema}` pairs — so that once a tag is (re-)applied at the current location, a same-named tag is also unset from any declared previous location. Only locations explicitly listed in `previous_tag_locations` are ever touched, so tags in other, undeclared databases/schemas (e.g. managed by an unrelated system) are left alone. Cleanup runs after the tag is applied at the current location (not before), and is skipped entirely when the meta value is `"public"`
- Fixed false `ERROR` log messages on successful `SET`/`UNSET TAG`/`POLICY` statements: the success check compared the stringified response object to the literal `"SUCCESS 1"`, which never matched; now checks `result['response']['code'] == "SUCCESS"` in `set_column_tag_value`, `add_aggregation_policy`, `drop_aggregation_policy`, `set_column_projection_policy`, `unset_column_projection_policy`, `add_row_access_policy`, and `drop_row_access_policy`

## Version 1.0.2 (2026-07-16)
- Fixed string concatenation in `set_column_tag_value` macro: replaced `+` operator with Jinja `~` operator to prevent type coercion errors when operands are not strings
- Renamed row access policy config key from `row_access_policy` to `access_policy` to avoid `dbt1000` warnings in dbt-snowflake 2.0+ (which now uses `row_access_policy` as a native config key). The old `row_access_policy` key is still supported as a fallback for backward compatibility.

## Version 1.0.1 (2026-06-22)
- Added support for top-level config keys (`config.row_access_policy`, `config.aggregation_policies`) as an alternative to `config.meta`, suppressing dbt-snowflake 2.0+ `dbt1000` warnings
- The `config.meta` approach remains the primary lookup (fusion approach); top-level config is used as a fallback
- Added `get_model_meta_item` helper macro to centralise config/meta resolution logic

## Version 1.0.0 (2025-05-10)
- **Breaking**: Bumped minimum dbt version to 1.9.0 and added forward compatibility for dbt 2.x/3.x (dbt-fusion)
- Fixed undefined variable `table_name` in `set_column_tag_value` macro (was `table_name`, should be `model_name`)
- Fixed undefined variable `model_alias` in `add_aggregation_policy`, `drop_aggregation_policy`, and `drop_row_access_policy` log messages
- Fixed undefined variable `column_name` in `add_aggregation_policy` and `drop_aggregation_policy` SQL statements
- Fixed parameter list mismatch in `drop_aggregation_policy` macro signature (removed extra `column_name` parameter)
- Fixed wrong tuple index in `apply_projection_policies` (`selectattr('21',...)` → `selectattr('1',...)`)
- Fixed dead code in `apply_aggregation_policies` that prevented cleanup of existing policies when meta key is absent
- Fixed typo in parameter name `materlization` → `materialization` across all helper macros
- Fixed incorrect description for `model_meta_contains_item` in macro docs
- Fixed README documentation errors (wrong macro names in section headers)
- Removed deprecated `target-path` and `clean-targets` from `dbt_project.yml`
- Added integration test suite with models and tests for all governance macros
- Added GitHub Actions CI pipeline (lint + integration tests across dbt 1.9.x and 1.10.x)
- Added GitHub Actions release workflow with version validation
- Updated LICENSE with copyright information
- Improved `.gitignore` with IDE, OS, and environment file exclusions

## Version 0.1.3 (2025-07-13)
- Fixed issue with row access policy not applying correctly.
- Added ability to handle metadata found under the config nodes of either the model or columns

## Version 0.1.2 (2025-05-16)
- Added support for new aggregation policies.
- Improved documentation for projection policies.
- Fixed logging messages for tags

## Version 0.1.1 (2025-05-15)
- Fix for applying aggregation policies

## Version 0.1.0 (2025-05-06)

- Initial release of the Monitorial Snowflake Data Governance Project.
- Added Aggregation Policies
- Added Projection Policies
- Added Row Based Access Control Policies
- Added Tags
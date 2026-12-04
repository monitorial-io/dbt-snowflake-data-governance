{% macro setup_stale_policy_locations() %}
{#
    Simulates leftover policies from a previous governance location by creating
    same-named row access / aggregation policies in the schema declared by the
    `previous_policy_locations` var (DBT_GOVERNANCE_TESTS_POLICIES_OLD by default)
    and re-pointing the already-built incremental test tables to them instead of
    the current-location policies.

    CI overrides `previous_policy_locations` per matrix leg via
    `dbt build --vars '{...}'` (not a nested Jinja/env_var default in
    dbt_project.yml -- some dbt engines don't reliably render Jinja expressions
    nested inside list-of-dict vars) so parallel jobs never share or
    CASCADE-drop each other's schema. This macro must be invoked with the same
    `--vars` override used for the surrounding `dbt build` calls.

    Must be run AFTER the first `dbt build` (so the test tables and
    current-location policies already exist) and BEFORE a second `dbt build`.
    That second run's post-hooks (with `previous_policy_locations` configured)
    should detect and drop these stale attachments, then re-attach the
    current-location policy.

        dbt run-operation setup_stale_policy_locations
#}
{% set governance_db = var("data_governance_database") %}
{% set policy_store = var("policy_store") %}
{% set old_location = var("previous_policy_locations")[0] %}
{% set old_db = old_location["database"] %}
{% set old_schema = old_location["schema"] %}
{% set test_db = target.database %}
{% set test_schema = target.schema | upper %}

{% do run_query("CREATE SCHEMA IF NOT EXISTS " ~ old_db ~ "." ~ old_schema) %}

{# Row access policy: re-point the table from the current location to a same-named policy at the old location #}
{% do run_query("CREATE ROW ACCESS POLICY IF NOT EXISTS " ~ old_db ~ "." ~ old_schema ~ ".RESTRICT_ROWS AS (id NUMBER) RETURNS BOOLEAN -> TRUE") %}
{% do run_query("ALTER TABLE " ~ test_db ~ "." ~ test_schema ~ ".TEST_ROW_ACCESS_POLICY_CLEANUP_MODEL DROP ROW ACCESS POLICY " ~ governance_db ~ "." ~ policy_store ~ ".RESTRICT_ROWS") %}
{% do run_query("ALTER TABLE " ~ test_db ~ "." ~ test_schema ~ ".TEST_ROW_ACCESS_POLICY_CLEANUP_MODEL ADD ROW ACCESS POLICY " ~ old_db ~ "." ~ old_schema ~ ".RESTRICT_ROWS ON (id)") %}

{# Aggregation policy: re-point the table from the current location to a same-named policy at the old location #}
{% do run_query("CREATE AGGREGATION POLICY IF NOT EXISTS " ~ old_db ~ "." ~ old_schema ~ ".AGG_MIN_GROUP_FIVE AS () RETURNS AGGREGATION_CONSTRAINT -> AGGREGATION_CONSTRAINT(MIN_GROUP_SIZE => 1)") %}
{% do run_query("ALTER TABLE " ~ test_db ~ "." ~ test_schema ~ ".TEST_AGGREGATION_POLICY_CLEANUP_MODEL SET AGGREGATION POLICY " ~ old_db ~ "." ~ old_schema ~ ".AGG_MIN_GROUP_FIVE ENTITY KEY (id) FORCE") %}

{{ log("Attached stale same-named policies at " ~ old_db ~ "." ~ old_schema ~ " to the cleanup test models, simulating leftover policies from before a governance location move.", info=True) }}
{% endmacro %}

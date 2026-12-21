{% macro assert_get_model_schema_full() %}
{#- Direct regression check for `get_model_schema_full` (macros/shared/get_model_schema_full.sql).
    A real end-to-end model with a null `model.database` can't be exercised via `dbt build`:
    dbt's own schema-cache warm-up lists schemas per distinct database across every node in the
    run and fails with "Database error while listing schemas in database "None"" as soon as any
    node's database is null, regardless of whether get_model_schema_full's fallback is correct.
    So this asserts the macro's behavior directly against fake model objects instead. #}
    {%- set null_database_model = namespace(database=none, schema='DBT_GOVERNANCE_TESTS') -%}
    {%- set result_null = dbt_monitorial_datagovernance.get_model_schema_full(null_database_model) -%}
    {%- set expected_null = target.database|upper ~ '.DBT_GOVERNANCE_TESTS' -%}
    {%- if result_null != expected_null -%}
        {%- do exceptions.raise_compiler_error("get_model_schema_full null-database fallback failed: expected '" ~ expected_null ~ "' but got '" ~ result_null ~ "'") -%}
    {%- else -%}
        {{ log("get_model_schema_full null-database fallback ............... [SUCCESS]", info=True) }}
    {%- endif -%}

    {%- set explicit_database_model = namespace(database='SOME_OTHER_DATABASE', schema='DBT_GOVERNANCE_TESTS') -%}
    {%- set result_explicit = dbt_monitorial_datagovernance.get_model_schema_full(explicit_database_model) -%}
    {%- set expected_explicit = 'SOME_OTHER_DATABASE.DBT_GOVERNANCE_TESTS' -%}
    {%- if result_explicit != expected_explicit -%}
        {%- do exceptions.raise_compiler_error("get_model_schema_full explicit-database case failed: expected '" ~ expected_explicit ~ "' but got '" ~ result_explicit ~ "'") -%}
    {%- else -%}
        {{ log("get_model_schema_full explicit-database case ............... [SUCCESS]", info=True) }}
    {%- endif -%}
{% endmacro %}

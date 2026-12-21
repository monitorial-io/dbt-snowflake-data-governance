{% macro generate_database_name(custom_database_name=none, node=none) -%}
    {#- Regression coverage for `get_model_schema_full` (macros/shared/get_model_schema_full.sql):
        simulates a downstream project whose own `generate_database_name` override omits the
        database for certain models (e.g. to keep compiled refs self-contained within whichever
        database they're cloned into), which makes the compiled `model.database` null. Here that
        only applies to `test_null_database_model`; every other model keeps dbt's normal default
        behavior so the rest of the suite is unaffected. #}
    {%- if node is not none and node.name == 'test_null_database_model' -%}
        {%- do return(none) -%}
    {%- elif custom_database_name is none -%}
        {{ return(target.database) }}
    {%- else -%}
        {{ return(custom_database_name) }}
    {%- endif -%}
{%- endmacro %}

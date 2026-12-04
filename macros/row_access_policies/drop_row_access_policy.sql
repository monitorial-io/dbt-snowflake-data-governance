{% macro drop_row_access_policy(materialization, model_schema, model_name, policy_name) %}
    {{ log("Removing row access policy " ~ policy_name ~ " for model " ~ model_schema|lower ~ "." ~ model_name|lower, info=True) }}
    {%- call statement('set_statement', fetch_result=True) -%}
        alter {{materialization}} {{model_schema|upper}}.{{model_name|upper}} drop row access policy {{ var("data_governance_database") }}.{{ var("policy_store") }}.{{ policy_name }};
    {%- endcall -%}
    {% set result = load_result('set_statement')%}
    {% if not dbt_monitorial_datagovernance.is_statement_success(result['response']) %}
        {{ log(result.data, info=True) }}
        {% do exceptions.raise_compiler_error("ERROR dropping row access policy " ~ policy_name ~ " on model '" ~ model_name|lower ~ "' ............... [" ~ result["response"]|string ~ "]") %}
    {% endif %}
{% endmacro %}
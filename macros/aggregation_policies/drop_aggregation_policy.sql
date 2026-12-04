{% macro drop_aggregation_policy(materialization, model_schema, model_name, policy_name, columns) %}
    {{ log("Removing aggregation policy " + policy_name + " for model " + model_schema|lower ~ "." ~ model_name|lower, info=True) }}
    {% if columns|length > 0 %}
        {%- call statement('set_statement', fetch_result=True) -%}
            alter {{materialization}} {{model_schema|upper}}.{{model_name|upper}} drop aggregation policy  {{ var("data_governance_database") }}.{{ var("policy_store") }}.{{ policy_name }} entity key ({{columns|join(',')}});
       {%- endcall -%}
    {% else %}
       {%- call statement('set_statement', fetch_result=True) -%}
            alter {{materialization}} {{model_schema|upper}}.{{model_name|upper}} drop aggregation policy  {{ var("data_governance_database") }}.{{ var("policy_store") }}.{{ policy_name }}
       {%- endcall -%}
    {% endif %}

    {% set result = load_result('set_statement')%}
    {% if not dbt_monitorial_datagovernance.is_statement_success(result['response']) %}
        {{ log(result.data, info=True) }}
        {% do exceptions.raise_compiler_error("ERROR dropping aggregation policy " ~ policy_name ~ " on model '" ~ model_name|lower ~ "' ............... [" ~ result["response"]|string ~ "]") %}
    {% endif %}
{% endmacro %}

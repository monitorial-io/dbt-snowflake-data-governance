{{ config(materialized='table') }}

select
    1 as id,
    'Jane Doe' as full_name,
    'Engineering' as department,
    100 as metric_value,
    'classified' as sensitive_data

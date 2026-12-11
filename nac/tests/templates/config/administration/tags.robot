*** Settings ***
Documentation   Verify Tags
Suite Setup     Login Crosswork
Suite Teardown  Run On Last Process   Logout Crosswork
Resource        ../../crosswork_common.resource
Default Tags    config   crosswork   administration   tags   robot:continue-on-failure

{% if crosswork.administration.tags is defined %}

*** Test Cases ***
Get Tags
    ${tags}=   Get All Query Items   /crosswork/inventory/v1/tags/query   tags   name
    ${count}=   Get Length   ${tags}
    Log   Items Read (Tags): ${count}
    Set Suite Variable   ${tags}

{% for tag in crosswork.administration.tags | default([]) %}
Verify Tag {{ tag.name }}
    ${tag}=   Json Search   ${tags}   [?name=={{ tag.name | normalize_jmes }}] | [0]
    IF   $tag is None
        Fail   Tag {{ tag.name }} not found on the controller
    ELSE
        Should Be Equal Value Json String   ${tag}   category   {{ tag.category }}   msg=category
        Should Be Equal Value Json String   ${tag}   tag_type   TAG_TYPE_USER_DEFINED   msg=tag_type
    END

{% endfor %}
{% endif %}

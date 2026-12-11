*** Settings ***
Library         pabot.PabotLib
Library         RequestsLibrary
Library         JMESPathLibrary
Library         Collections
Library         OperatingSystem
Library         DateTime
Library         ./lib/CrossworkRoles.py
Library         ./lib/CrossworkNotificationPolicies.py

*** Variables ***
${FORM_HEADERS}   {"Content-Type": "application/x-www-form-urlencoded", "Accept": "text/plain, application/json"}
${SESSION}        crosswork

*** Keywords ***
### Keywords for the login and the token ###
Get Crosswork TLS Verify
    [Documentation]   Return True to verify the TLS certificate, only when CW_INSECURE is false.
    ${insecure}=   Get Environment Variable   CW_INSECURE   true
    ${verify}=   Evaluate   $insecure.strip().lower() in ('false', '0', 'no')
    RETURN   ${verify}

Request Crosswork JWT
    [Documentation]   Exchange the shared ticket for a JWT and share it with its expiry.
    ...               The ticket and the token are never logged (Set Log Level NONE around them), and the ticket is read
    ...               here and not passed as an argument, because the arguments of a keyword are logged.
    ${log_level}=   Set Log Level   NONE
    TRY
        ${tgt}=   Get Parallel Value For Key   cw_tgt
        ${service}=   Set Variable   %{CW_URL}/app-dashboard
        &{form}=   Create Dictionary   tgt=${tgt}   service=${service}
        ${headers}=   Evaluate   json.loads($FORM_HEADERS)   modules=json
        ${response}=   POST On Session   login   /crosswork/sso/v2/tickets/jwt   data=${form}   headers=${headers}
        ${jwt}=   Evaluate   $response.text.strip()
        ${expiry}=   Evaluate   json.loads(base64.urlsafe_b64decode($jwt.split('.')[1] + '=' * (-len($jwt.split('.')[1]) % 4)))['exp']   modules=json,base64
        Set Parallel Value For Key   cw_jwt   ${jwt}
        Set Parallel Value For Key   cw_jwt_expiry   ${expiry}
    FINALLY
        Set Log Level   ${log_level}
    END

Get Crosswork Ticket And Token
    [Documentation]   Log in once and share the SSO ticket and JWT between the workers.
    ${verify}=   Get Crosswork TLS Verify
    ${log_level}=   Set Log Level   NONE
    TRY
        Create Session   login   %{CW_URL}   verify=${verify}   disable_warnings=1
        &{form}=   Create Dictionary   username=%{CW_USERNAME}   password=%{CW_PASSWORD}
        ${headers}=   Evaluate   json.loads($FORM_HEADERS)   modules=json
        ${response}=   POST On Session   login   /crosswork/sso/v1/tickets   data=${form}   headers=${headers}
        ${tgt}=   Evaluate   $response.text.strip()
        Should Start With   ${tgt}   TGT-   msg=Crosswork did not return a ticket
        Set Parallel Value For Key   cw_tgt   ${tgt}
    FINALLY
        Set Log Level   ${log_level}
    END
    Request Crosswork JWT

Verify Crosswork Token
    [Documentation]   Refresh the shared JWT within CW_TOKEN_REFRESH_BUFFER seconds (default 120) of expiry, under a lock.
    ${buffer}=   Get Environment Variable   CW_TOKEN_REFRESH_BUFFER   120
    ${now}=   Get Current Date   result_format=epoch
    ${expiry}=   Get Parallel Value For Key   cw_jwt_expiry
    ${expiring}=   Evaluate   ${expiry} - ${now} <= ${buffer}
    IF   ${expiring}
        Acquire Lock   cw_token_refresh
        TRY
            ${now}=   Get Current Date   result_format=epoch
            ${expiry}=   Get Parallel Value For Key   cw_jwt_expiry
            ${expiring}=   Evaluate   ${expiry} - ${now} <= ${buffer}
            IF   ${expiring}
                Request Crosswork JWT
            END
        FINALLY
            Release Lock   cw_token_refresh
        END
    END

Login Crosswork
    [Documentation]   Log in once for all workers, then create this worker's session.
    Run Only Once   Get Crosswork Ticket And Token
    Wait Until Keyword Succeeds   5x   2s   Create Crosswork Session

Create Crosswork Session
    [Documentation]   Create this worker's session; fails until the shared token is written, so Login Crosswork retries it.
    ${verify}=   Get Crosswork TLS Verify
    ${log_level}=   Set Log Level   NONE
    TRY
        ${jwt}=   Get Parallel Value For Key   cw_jwt
        Should Not Be Empty   ${jwt}   msg=The shared Crosswork token is not ready
    FINALLY
        Set Log Level   ${log_level}
    END
    Create Session   ${SESSION}   %{CW_URL}   verify=${verify}   disable_warnings=1

Logout Crosswork
    [Documentation]   Delete the SSO ticket of the login.
    ${verify}=   Get Crosswork TLS Verify
    ${log_level}=   Set Log Level   NONE
    TRY
        ${tgt}=   Get Parallel Value For Key   cw_tgt
        ${jwt}=   Get Parallel Value For Key   cw_jwt
        &{headers}=   Create Dictionary   Authorization=Bearer ${jwt}   Accept=application/json
        Create Session   logout   %{CW_URL}   verify=${verify}   disable_warnings=1
        DELETE On Session   logout   /crosswork/sso/v1/tickets/${tgt}   headers=${headers}   expected_status=any
    FINALLY
        Set Log Level   ${log_level}
    END

### Keywords for the requests ###
Send Crosswork Request
    [Documentation]   Send one request with the current JWT, hidden from the log.
    [Arguments]   ${method}   ${session}   ${url}   ${params}=${None}   ${body}=${None}   ${accept}=application/json
    Verify Crosswork Token
    ${log_level}=   Set Log Level   NONE
    TRY
        ${jwt}=   Get Parallel Value For Key   cw_jwt
        &{headers}=   Create Dictionary   Authorization=Bearer ${jwt}   Accept=${accept}   Content-Type=application/json
        IF   $method == 'GET'
            ${response}=   Wait Until Keyword Succeeds   5x   2s   GET On Session   ${session}   ${url}   params=${params}   headers=${headers}
        ELSE
            ${response}=   Wait Until Keyword Succeeds   5x   2s   POST On Session   ${session}   ${url}   json=${body}   headers=${headers}
        END
    FINALLY
        Set Log Level   ${log_level}
    END
    RETURN   ${response}

GET On Session With Retry
    [Documentation]   GET a path with the JWT, retried.
    [Arguments]   ${session}   ${url}   ${params}=${None}
    ${response}=   Send Crosswork Request   GET   ${session}   ${url}   params=${params}
    RETURN   ${response}

GET Restconf On Session With Retry
    [Documentation]   Read through the NSO proxy (application/yang-data+json).
    [Arguments]   ${session}   ${url}   ${params}=${None}
    ${response}=   Send Crosswork Request   GET   ${session}   ${url}   params=${params}   accept=application/yang-data+json
    RETURN   ${response}

POST On Session With Retry
    [Documentation]   POST a body to a path with the JWT, retried.
    [Arguments]   ${session}   ${url}   ${body}=${None}
    ${response}=   Send Crosswork Request   POST   ${session}   ${url}   body=${body}
    RETURN   ${response}

Get All Query Items
    [Documentation]   Read all items of a POST .../query list, once each by item_key.
    [Arguments]   ${path}   ${items_key}   ${item_key}   ${cursor_key}=${EMPTY}   ${limit}=${500}
    ${items}=   Create List
    ${seen}=   Create List
    ${cursor}=   Set Variable   ${EMPTY}
    FOR   ${page}   IN RANGE   100
        &{body}=   Create Dictionary   limit=${limit}
        IF   $cursor != ''
            Set To Dictionary   ${body}   next_from=${cursor}
        END
        ${response}=   POST On Session With Retry   ${SESSION}   ${path}   ${body}
        ${json}=   Set Variable   ${response.json()}
        ${page_items}=   Evaluate   $json.get($items_key) or []
        ${new}=   Set Variable   ${0}
        FOR   ${item}   IN   @{page_items}
            ${key}=   Get From Dictionary   ${item}   ${item_key}
            IF   $key not in $seen
                Append To List   ${seen}   ${key}
                Append To List   ${items}   ${item}
                ${new}=   Evaluate   ${new} + 1
            END
        END
        ${total}=   Evaluate   $json.get('total_count', 0)
        ${done}=   Evaluate   ${new} == 0 or len($seen) >= ${total} or not $cursor_key
        IF   ${done}
            BREAK
        END
        ${cursor}=   Get From Dictionary   ${page_items}[-1]   ${cursor_key}
    END
    RETURN   ${items}


### Keywords for the assertions ###
Should Be Equal Value Json String
    [Documentation]   Compare the string at a JMESPath with the expected value.
    [Arguments]   ${json}   ${jmes_path}   ${expected_value}=${EMPTY}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search String   ${json}   ${jmes_path}
    Should Be Equal As Strings   ${expected_value}   ${actual_value}   values=False   msg=${msg} expected: '${expected_value}' and got: '${actual_value}'

Should Be Equal Value Json List
    [Documentation]   Compare the list at a JMESPath with the expected list, ignoring order.
    [Arguments]   ${json}   ${jmes_path}   ${expected_value}=${None}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search List   ${json}   ${jmes_path}
    Lists Should Be Equal   ${expected_value}   ${actual_value}   ignore_order=True   values=False   msg=${msg} expected: '${expected_value}' and got: '${actual_value}'

Should Be Equal Value Json Boolean
    [Documentation]   A missing flag counts as False.
    [Arguments]   ${json}   ${jmes_path}   ${expected_value}=${EMPTY}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search String   ${json}   ${jmes_path}
    ${actual_value}=   Set Variable If   $actual_value == ''   False   ${actual_value}
    Should Be Equal As Strings   ${expected_value}   ${actual_value}   values=False   msg=${msg} expected: '${expected_value}' and got: '${actual_value}'

Should Be Equal Value Json Number
    [Documentation]   Compare the number at a JMESPath with the expected value; fail when there is none.
    [Arguments]   ${json}   ${jmes_path}   ${expected_value}=${EMPTY}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search String   ${json}   ${jmes_path}
    IF   $actual_value == ''
        Fail   ${msg} expected: '${expected_value}' and got no value
    END
    Should Be Equal As Numbers   ${expected_value}   ${actual_value}   values=False   msg=${msg} expected: '${expected_value}' and got: '${actual_value}'

Should Be Present Value Json
    [Documentation]   The controller masks the value; only its presence is checked.
    [Arguments]   ${json}   ${jmes_path}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search String   ${json}   ${jmes_path}
    Should Not Be Empty   ${actual_value}   msg=${msg} expected a value and found none

Should Be Present Node Json
    [Documentation]   A presence container or empty leaf holds no value; only its existence is checked.
    [Arguments]   ${json}   ${jmes_path}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search   ${json}   ${jmes_path}
    Should Not Be Equal   ${actual_value}   ${None}   msg=${msg} expected the node to exist

Should Be Absent Value Json
    [Documentation]   Fail when the JMESPath holds a value.
    [Arguments]   ${json}   ${jmes_path}   ${msg}=${EMPTY}
    ${actual_value}=   Json Search   ${json}   ${jmes_path}
    Should Be Equal   ${actual_value}   ${None}   msg=${msg} expected no value and got: '${actual_value}'

### Keywords for commonGrouping API ###
Read Group Tree
    [Documentation]   Read a classifier's groups into the suite variables ${tree}, ${root} and ${names_by_uuid}.
    [Arguments]   ${classifier}
    ${roots}=   GET On Session With Retry   ${SESSION}   /crosswork/grouping/v1/grouping/group/root/${classifier}/uuid
    ${queue}=   Evaluate   [(uuid, '') for uuid in $roots.json()]
    &{tree}=   Create Dictionary
    WHILE   $queue
        ${item}=   Remove From List   ${queue}   0
        ${response}=   GET On Session With Retry   ${SESSION}   /crosswork/grouping/v1/grouping/groups/${item}[0]
        FOR   ${group}   IN   @{response.json()}
            IF   $group['uuid'] == $item[0]
                ${path}=   Evaluate   ($item[1] + '/' if $item[1] else '') + $group['name']
                Set To Dictionary   ${tree}   ${path}=${group}
                FOR   ${child}   IN   @{group.get('children', [])}
                    ${entry}=   Evaluate   ($child['uuid'], $path)
                    Append To List   ${queue}   ${entry}
                END
            END
        END
    END
    ${root}=   Evaluate   [key for key, group in $tree.items() if group.get('discoveryType') == 'StaticSystem' and group.get('operations', {}).get('subGrp')][0]
    ${nodes}=   Get All Query Items   /crosswork/inventory/v1/nodes/query   data   uuid   uuid
    ${names_by_uuid}=   Evaluate   {node['uuid']: node['inventory_id'] for node in $nodes}
    Set Suite Variable   ${tree}
    Set Suite Variable   ${root}
    Set Suite Variable   ${names_by_uuid}

Verify Group
    [Documentation]   Check a group against the controller; needs Read Group Tree first.
    [Arguments]   ${path}   ${label}   ${description}   ${kind}   ${expected_children}   ${expected_members}
    ${full_path}=   Set Variable   ${root}/${path}
    ${group}=   Evaluate   $tree.get($full_path)
    IF   $group is None
        Fail   ${label} ${path} not found on the controller
    ELSE
        ${response}=   GET On Session With Retry   ${SESSION}   /crosswork/grouping/v1/grouping/group/${group}[uuid]/details
        Should Be Equal Value Json String   ${response.json()}   group.description   ${description}   msg=description
        ${children}=   Evaluate   [key[len($full_path) + 1:] for key in $tree if key.startswith($full_path + '/') and '/' not in key[len($full_path) + 1:]]
        Lists Should Be Equal   ${expected_children}   ${children}   ignore_order=True   msg=groups expected: '${expected_children}' and got: '${children}'
        ${url}=   Set Variable If   $kind == 'devices'   /crosswork/grouping/v1/grouping/device/${group}[uuid]?   /crosswork/grouping/v1/grouping/port/${group}[uuid]?mode=Manual&
        ${members}=   Create List
        FOR   ${page}   IN RANGE   1000
            ${start}=   Get Length   ${members}
            ${end}=   Evaluate   $start + 100
            ${response}=   GET On Session With Retry   ${SESSION}   ${url}start=${start}&end=${end}
            IF   $kind == 'devices'
                ${page_members}=   Evaluate   [$names_by_uuid.get(item['uuid'], item['uuid']) for item in $response.json().get('devices', [])]
            ELSE
                ${page_members}=   Evaluate   [$names_by_uuid.get(item['deviceUuid'], item['deviceUuid']) + '|' + item['portName'] for item in $response.json().get('ports', [])]
            END
            IF   not $page_members
                BREAK
            END
            ${members}=   Combine Lists   ${members}   ${page_members}
            IF   len($members) >= int($response.json().get('total', 0))
                BREAK
            END
        END
        Lists Should Be Equal   ${expected_members}   ${members}   ignore_order=True   msg=${kind} expected: '${expected_members}' and got: '${members}'
    END

Get Group Rule Conditions
    [Documentation]   The conditions of a group's dynamic rule as attribute|operator|value|logical rows, or None without a rule.
    [Arguments]   ${path}
    ${uuid}=   Evaluate   $tree.get($root + '/' + $path, {}).get('uuid')
    ${rows}=   Create List
    IF   $uuid is not None
        ${response}=   GET On Session With Retry   ${SESSION}   /crosswork/grouping/v1/grouping/rule/group/${uuid}
        ${text}=   Evaluate   $response.json().get('rule', {}).get('conditions', '{"conditions": []}')
        ${rows}=   Evaluate   ['|'.join([c['attributeName'], (c.get('stringCondition') or c.get('numericCondition'))['operator'], c.get('value', ''), c.get('logicalOperator', '')]) for c in sorted(json.loads($text)['conditions'], key=lambda c: c['order'])]   modules=json
    END
    RETURN   ${rows}

### Keywords for the Golden Configuration API ###
Get All Golden Config Items
    [Documentation]   Read every item of a POST .../query list; the page number starts at 0 (at 1 on the MOP lists).
    [Arguments]   ${path}   ${first_page}=${0}   ${size}=${100}
    ${items}=   Create List
    FOR   ${page}   IN RANGE   ${first_page}   ${first_page + 1000}
        &{pagination}=   Create Dictionary   pageNumber=${page}   pageSize=${size}
        &{body}=   Create Dictionary   pagination=${pagination}
        ${response}=   POST On Session With Retry   ${SESSION}   ${path}   ${body}
        ${json}=   Set Variable   ${response.json()}
        ${page_items}=   Evaluate   $json.get('data') or []
        ${items}=   Combine Lists   ${items}   ${page_items}
        ${last}=   Evaluate   $json.get('pagination', {}).get('last', False)
        ${done}=   Evaluate   len($page_items) < ${size} or $last
        IF   ${done}
            BREAK
        END
    END
    RETURN   ${items}

Get Conformance Check Flag
    [Documentation]   Check conformance only when GC_CONFORMANCE_CHECK is true (off by default).
    ${check}=   Get Environment Variable   GC_CONFORMANCE_CHECK   false
    ${enabled}=   Evaluate   $check.strip().lower() in ('true', '1', 'yes')
    RETURN   ${enabled}

Golden Config Devices Are Applied
    [Documentation]   Fail unless the template is applied to every expected device.
    [Arguments]   ${template_id}   ${expected}
    ${applications}=   Get All Golden Config Items   /crosswork/cwms/gc/v1/template/${template_id}/devices/query
    FOR   ${device}   IN   @{expected}
        ${application}=   Json Search   ${applications}   [?deviceName=='${device}'] | [0]
        IF   $application is None
            Fail   Template ${template_id} is not applied to device ${device}
        END
    END

Golden Config Devices Are Conformant
    [Documentation]   Fail unless the controller calls every expected device conformant.
    [Arguments]   ${template_id}   ${expected}
    ${applications}=   Get All Golden Config Items   /crosswork/cwms/gc/v1/template/${template_id}/devices/query
    FOR   ${device}   IN   @{expected}
        ${application}=   Json Search   ${applications}   [?deviceName=='${device}'] | [0]
        IF   $application is None
            Fail   Template ${template_id} is not applied to device ${device}
        END
        Should Be Equal As Strings   ${application['conformant']}   True   msg=device ${device} conformant
    END

Verify Golden Config Devices Applied
    [Documentation]   Retry for up to two minutes until the template shows as applied to the expected devices.
    [Arguments]   ${template_id}   ${expected}
    IF   len($expected) > 0
        Wait Until Keyword Succeeds   24x   5s   Golden Config Devices Are Applied   ${template_id}   ${expected}
    END

Verify Golden Config Devices Conformant
    [Documentation]   Devices turn conformant about 45 seconds after a job, so retry for up to two minutes.
    [Arguments]   ${template_id}   ${expected}
    IF   len($expected) > 0
        Wait Until Keyword Succeeds   24x   5s   Golden Config Devices Are Conformant   ${template_id}   ${expected}
    END

### Keywords for the Config Templates API ###
Get All Config Template Items
    [Documentation]   Read every template of POST .../templates/query, page by page; the page number starts at 0.
    [Arguments]   ${size}=${100}
    ${items}=   Create List
    FOR   ${page}   IN RANGE   1000
        &{body}=   Create Dictionary
        ${response}=   POST On Session With Retry   ${SESSION}   /crosswork/config/v1/templates/query?page=${page}&size=${size}   ${body}
        ${json}=   Set Variable   ${response.json()}
        ${page_items}=   Evaluate   $json.get('template') or []
        ${items}=   Combine Lists   ${items}   ${page_items}
        IF   len($page_items) < ${size}
            BREAK
        END
    END
    RETURN   ${items}

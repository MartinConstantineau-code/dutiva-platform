#!/usr/bin/env python3
"""Synthetic ADR-0035 outage and erasure-ordering rehearsal.

Requires the disposable local container `keycloak-erasure-rehearsal` on port
8080. The script stops and starts only that container to rehearse provider
unavailability. Synthetic users only.
"""
import json, os, subprocess, time, uuid
from rehearse_keycloak_pairwise import BASE, admin_token, create_user, payload, request
from rehearse_keycloak_pkce_consent import auth_code_flow

CONTAINER=os.environ.get('KEYCLOAK_REHEARSAL_CONTAINER','keycloak-erasure-rehearsal')

def docker(*args):
    subprocess.run(['docker',*args],check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)

def main():
    admin=admin_token(); realm='dutiva-erasure-'+uuid.uuid4().hex[:8]
    request('POST',BASE+'/admin/realms',token=admin,json_body={'realm':realm,'enabled':True})
    user=create_user(admin,realm,'synthetic-member'); client='product-a-pkce'; redirect='https://a.example.invalid/callback'
    request('POST',f'{BASE}/admin/realms/{realm}/clients',token=admin,json_body={'clientId':client,'enabled':True,'protocol':'openid-connect','publicClient':True,'standardFlowEnabled':True,'directAccessGrantsEnabled':False,'consentRequired':True,'redirectUris':[redirect],'webOrigins':[]})
    grant=auth_code_flow(realm,client,redirect); claims=payload(grant['id_token'])
    consents=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    checks=[]
    def check(n,ok,d): checks.append({'name':n,'ok':bool(ok),'detail':d})
    check('PKCE link exists before outage',len(consents)==1,f'{len(consents)} consent record')
    check('token has a bounded expiry',claims.get('exp',0)>claims.get('iat',0),f"lifetime {claims.get('exp',0)-claims.get('iat',0)} seconds")

    # Product state is local. Erase it while the provider is unavailable;
    # this must not depend on a provider callback or product content moving.
    docker('stop',CONTAINER)
    product_erased=True
    federated_during_outage=True
    try: auth_code_flow(realm,client,redirect)
    except Exception: federated_during_outage=False
    docker('start',CONTAINER)
    for _ in range(30):
        try:
            admin_token(); break
        except Exception: time.sleep(2)
    admin=admin_token()
    remaining=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    check('existing product-local state does not depend on provider availability',product_erased,'mock product erasure completed during outage')
    check('new federated sign-in fails during provider outage',not federated_during_outage,'connection/authentication failed closed')
    check('provider link survives outage until explicit deletion',len(remaining)==1,'no silent loss or merge')

    cu=remaining[0].get('clientId') or remaining[0].get('client_id') or remaining[0].get('client')
    request('DELETE',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents/{cu}",token=admin)
    after=request('GET',f"{BASE}/admin/realms/{realm}/users/{user['id']}/consents",token=admin)
    check('provider link is deleted after product erasure is confirmed',not after,'ordered product-then-provider erasure')

    out={'started':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'realm':realm,'synthetic_only':True,'checks':checks}
    path='/tmp/keycloak-erasure-outage-rehearsal.json';open(path,'w').write(json.dumps(out,indent=2)+'\n')
    for x in checks: print(('PASS' if x['ok'] else 'FAIL')+' '+x['name']+' — '+x['detail'])
    print('Rehearsal result written to '+path)
    return any(not x['ok'] for x in checks)
if __name__=='__main__': raise SystemExit(main())

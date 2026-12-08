-- CYPMBX LEGACY-R02D F51 — recover canonical BP01-BP15 from verified legacy source.
-- Source: Google Sheet 13u8ek8NbGVw2gLuMF7Gcy_MBjTpMRLNOfB3-OjIRQJg
-- Export SHA256: c4dcb1cc19e8978f9ce63f9a92fd90a344110007deeabe8b3647265798ed7c60
-- Inventory transaction rows are intentionally NOT imported by this migration.
-- Legacy inventory source contains only controlled fixtures and orphaned references.

create or replace function bp.apply_cyp_legacy_bp_profiles()
returns jsonb
language plpgsql
security definer
set search_path=''
as $$
declare
  v_bu uuid;
  v_bu_count integer;
  v_actor constant uuid:='f5100000-0000-0000-0000-000000000001'::uuid;
  v_profile_id uuid;
  v_current_version_id uuid;
  v_existing integer:=0;
  v_inserted integer:=0;
  r record;
begin
  select count(*),min(id::text)::uuid into v_bu_count,v_bu
  from platform.business_units
  where code='CYP' and status='ACTIVE';

  if v_bu_count=0 then
    return jsonb_build_object('applied',false,'reason','CYP_BUSINESS_UNIT_MISSING','inserted',0,'existing',0);
  end if;
  if v_bu_count<>1 then
    raise exception 'F51_BP_PROFILE_CONFLICT: expected one active CYP business unit, found %',v_bu_count;
  end if;

  insert into auth.users(
    id,aud,role,raw_user_meta_data,is_sso_user,is_anonymous,created_at,updated_at
  ) values(
    v_actor,'authenticated','authenticated',
    '{"system_actor":true,"purpose":"CYPMBX_LEGACY_MIGRATION"}'::jsonb,
    false,false,now(),now()
  )
  on conflict(id) do nothing;

  insert into iam.users(id,display_name,status,metadata)
  values(
    v_actor,'CYPMBX Legacy Migration','DISABLED',
    jsonb_build_object(
      'system_actor',true,
      'purpose','F51_LEGACY_MIGRATION',
      'source_file_id','13u8ek8NbGVw2gLuMF7Gcy_MBjTpMRLNOfB3-OjIRQJg',
      'source_sha256','c4dcb1cc19e8978f9ce63f9a92fd90a344110007deeabe8b3647265798ed7c60'
    )
  )
  on conflict(id) do update
  set display_name=excluded.display_name,
      status='DISABLED',
      metadata=excluded.metadata,
      updated_at=now();

  for r in
    select *
    from (values
      ('BP01','b5100000-0000-0000-0000-000000000001'::uuid,'b5200000-0000-0000-0000-000000000001'::uuid,0.20::numeric,0.10::numeric,'BP-BP01-V1'),
      ('BP02','b5100000-0000-0000-0000-000000000002'::uuid,'b5200000-0000-0000-0000-000000000002'::uuid,0.18::numeric,0.08::numeric,'BP-BP02-V1'),
      ('BP03','b5100000-0000-0000-0000-000000000003'::uuid,'b5200000-0000-0000-0000-000000000003'::uuid,0.15::numeric,0.05::numeric,'BP-BP03-V1'),
      ('BP04','b5100000-0000-0000-0000-000000000004'::uuid,'b5200000-0000-0000-0000-000000000004'::uuid,0.19::numeric,0.07::numeric,'BP-BP04-V1'),
      ('BP05','b5100000-0000-0000-0000-000000000005'::uuid,'b5200000-0000-0000-0000-000000000005'::uuid,0.20::numeric,0.10::numeric,'BP-BP05-V1'),
      ('BP06','b5100000-0000-0000-0000-000000000006'::uuid,'b5200000-0000-0000-0000-000000000006'::uuid,0.15::numeric,0.08::numeric,'BP-BP06-V1'),
      ('BP07','b5100000-0000-0000-0000-000000000007'::uuid,'b5200000-0000-0000-0000-000000000007'::uuid,0.13::numeric,0.06::numeric,'BP-BP07-V1'),
      ('BP08','b5100000-0000-0000-0000-000000000008'::uuid,'b5200000-0000-0000-0000-000000000008'::uuid,0.10::numeric,0.03::numeric,'BP-BP08-V1'),
      ('BP09','b5100000-0000-0000-0000-000000000009'::uuid,'b5200000-0000-0000-0000-000000000009'::uuid,0.30::numeric,0.19::numeric,'BP-BP09-V1'),
      ('BP10','b5100000-0000-0000-0000-000000000010'::uuid,'b5200000-0000-0000-0000-000000000010'::uuid,0.25::numeric,0.09::numeric,'BP-BP10-V1'),
      ('BP11','b5100000-0000-0000-0000-000000000011'::uuid,'b5200000-0000-0000-0000-000000000011'::uuid,0.32::numeric,0.17::numeric,'BP-BP11-V1'),
      ('BP12','b5100000-0000-0000-0000-000000000012'::uuid,'b5200000-0000-0000-0000-000000000012'::uuid,0.12::numeric,0.07::numeric,'BP-BP12-V1'),
      ('BP13','b5100000-0000-0000-0000-000000000013'::uuid,'b5200000-0000-0000-0000-000000000013'::uuid,0.20::numeric,0.10::numeric,'BP-BP13-V1'),
      ('BP14','b5100000-0000-0000-0000-000000000014'::uuid,'b5200000-0000-0000-0000-000000000014'::uuid,0.10::numeric,0.03::numeric,'BP-BP14-V1'),
      ('BP15','b5100000-0000-0000-0000-000000000015'::uuid,'b5200000-0000-0000-0000-000000000015'::uuid,0.32::numeric,0.12::numeric,'BP-BP15-V1')
    ) x(code,profile_id,version_id,opening_pct,closing_pct,legacy_bp_id)
  loop
    v_profile_id:=null;
    v_current_version_id:=null;

    select p.id,p.current_profile_version_id
    into v_profile_id,v_current_version_id
    from bp.profiles p
    where p.business_unit_id=v_bu and p.code=r.code;

    if v_profile_id is not null then
      if v_current_version_id is null or not exists(
        select 1
        from bp.profile_versions pv
        where pv.id=v_current_version_id
          and pv.profile_id=v_profile_id
          and pv.status='PUBLISHED'
          and pv.version_no=1
          and pv.opening_pct=r.opening_pct
          and pv.closing_pct=r.closing_pct
          and pv.rounding_mode='CEILING'
          and pv.rounding_increment=50
      ) then
        raise exception 'F51_BP_PROFILE_CONFLICT: existing % differs from verified legacy V1',r.code;
      end if;
      v_existing:=v_existing+1;
      continue;
    end if;

    insert into bp.profiles(
      id,business_unit_id,code,name,status,created_at,created_by,updated_at,updated_by
    ) values(
      r.profile_id,v_bu,r.code,r.code,'ACTIVE',
      '2026-09-29T11:04:38-04:00'::timestamptz,v_actor,
      '2026-09-29T11:04:38-04:00'::timestamptz,v_actor
    );

    insert into bp.profile_versions(
      id,profile_id,version_no,status,opening_pct,closing_pct,
      rounding_mode,rounding_increment,valid_from,valid_to,rules_json,
      published_at,published_by,created_at,created_by
    ) values(
      r.version_id,r.profile_id,1,'PUBLISHED',r.opening_pct,r.closing_pct,
      'CEILING',50,
      '2026-09-29T00:00:00-04:00'::timestamptz,null,
      jsonb_build_object(
        'legacy_source_file_id','13u8ek8NbGVw2gLuMF7Gcy_MBjTpMRLNOfB3-OjIRQJg',
        'legacy_source_sha256','c4dcb1cc19e8978f9ce63f9a92fd90a344110007deeabe8b3647265798ed7c60',
        'legacy_bp_id',r.legacy_bp_id,
        'migration_phase','F51'
      ),
      '2026-09-29T11:04:38-04:00'::timestamptz,v_actor,
      '2026-09-29T11:04:38-04:00'::timestamptz,v_actor
    );

    update bp.profiles
    set current_profile_version_id=r.version_id
    where id=r.profile_id;

    v_inserted:=v_inserted+1;
  end loop;

  return jsonb_build_object(
    'applied',true,
    'business_unit_id',v_bu,
    'inserted',v_inserted,
    'existing',v_existing,
    'profiles_total',v_inserted+v_existing,
    'source_sha256','c4dcb1cc19e8978f9ce63f9a92fd90a344110007deeabe8b3647265798ed7c60'
  );
end $$;

revoke all on function bp.apply_cyp_legacy_bp_profiles() from public,anon,authenticated;
grant execute on function bp.apply_cyp_legacy_bp_profiles() to app_worker;

-- Existing DEV-like environments already have the CYP scope when this migration is applied.
select bp.apply_cyp_legacy_bp_profiles();

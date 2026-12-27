alter table public.parties drop constraint if exists parties_party_type_check;
alter table public.parties add constraint parties_party_type_check
  check (party_type in ('supplier','buyer','both','other','driver'));

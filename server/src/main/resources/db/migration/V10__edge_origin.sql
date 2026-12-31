-- Contracts and repository scans both describe a consumer, so each refreshes only its own edges.
alter table dependency_edge add column origin varchar(32);

-- Edges an earlier Anypoint sync wrote: whole-API only, with no repository behind the manifest.
update dependency_edge set origin = 'anypoint'
where endpoint = '*' and field is null
  and manifest_id in (select id from dependency_manifest where source_repo is null and slack_channel is null)
  and manifest_id not in (select manifest_id from dependency_manifest_reviewer);

-- That sync also stored the environment name as the owning team.
update dependency_manifest set owner_team = null
where id in (select manifest_id from dependency_edge where origin = 'anypoint')
  and id not in (select manifest_id from dependency_edge where origin is null);

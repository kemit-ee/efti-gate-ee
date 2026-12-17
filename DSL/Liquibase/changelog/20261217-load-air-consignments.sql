--liquibase formatted sql

--changeset efti:load-air-consignments context:dev,prelive,test
-- Air consignments (datasetId ...0030-0034). Search columns are taken from docs/test-cases/data/air/*.xml.
INSERT INTO consignments (
  dataset_id, platform_id, gate_id, xml, status, transport_mode,
  acceptance_date, acceptance_country, delivery_date, delivery_country, dangerous_goods,
  main_transport_id, main_transport_type, transport_reg_country,
  loading_date, loading_country, unloading_date, unloading_country
) VALUES
  ('11111111-0000-4000-8000-000000000030', 'mock', 'EU-EE', '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>D-ABTL</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>', 'ACTIVE', '4',
   '2026-12-17T14:30:00+02:00', 'EE', '2026-12-17T00:00:00Z', 'DE', '3',
   'D-ABTL', '4000', 'DE',
   '2026-12-17T16:10:00+02:00', 'EE', '2026-12-17T00:00:00Z', 'DE'),
  ('11111111-0000-4000-8000-000000000031', 'mock', 'EU-EE', '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>OH-LWA</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>', 'ACTIVE', '4',
   '2026-12-18T09:15:00+02:00', 'FI', '2026-12-19T00:00:00Z', 'JP', '0',
   'OH-LWA', '4000', 'FI',
   '2026-12-18T15:40:00+02:00', 'FI', '2026-12-19T00:00:00Z', 'JP'),
  ('11111111-0000-4000-8000-000000000032', 'mock', 'EU-EE', '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>D-ALEI</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>', 'ACTIVE', '4',
   '2026-12-17T22:50:00+01:00', 'DE', '2026-12-18T00:00:00Z', 'EE', '9',
   'D-ALEI', '4000', 'DE',
   '2026-12-17T23:30:00+01:00', 'DE', '2026-12-18T00:00:00Z', 'EE'),
  ('11111111-0000-4000-8000-000000000033', 'mock', 'EU-EE', '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>YL-CSL</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>', 'ACTIVE', '4',
   '2026-12-19T10:45:00+02:00', 'LV', '2026-12-19T00:00:00Z', 'EE', '6',
   'YL-CSL', '4000', 'LV',
   '2026-12-19T11:20:00+02:00', 'LV', '2026-12-19T00:00:00Z', 'EE'),
  ('11111111-0000-4000-8000-000000000034', 'mock', 'EU-EE', '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>D-ALFA</ID></MainCarriageTransportMeansIDParameterScope></ParameterIDSetCriteria>', 'ACTIVE', '4',
   '2026-12-16T18:30:00-06:00', 'US', '2026-12-19T00:00:00Z', 'EE', '8',
   'D-ALFA', '4000', 'DE',
   '2026-12-16T20:10:00-06:00', 'US', '2026-12-17T00:00:00Z', 'DE');

-- Append-only: undoing is a newer INACTIVE row per dataset, not a DELETE.
--rollback INSERT INTO consignments (dataset_id, platform_id, gate_id, xml, status) SELECT dataset_id, platform_id, gate_id, xml, 'INACTIVE' FROM consignments WHERE dataset_id IN ('11111111-0000-4000-8000-000000000030', '11111111-0000-4000-8000-000000000031', '11111111-0000-4000-8000-000000000032', '11111111-0000-4000-8000-000000000033', '11111111-0000-4000-8000-000000000034');

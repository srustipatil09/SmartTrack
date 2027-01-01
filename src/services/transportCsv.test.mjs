import assert from 'node:assert/strict';
import test from 'node:test';
import { parseCsv, validateTransportData } from '../../scripts/validate-transport-csv.mjs';

function validFiles() {
  return {
    'routes.csv': 'route_key,name,direction,origin,destination\nnorth,North,Northbound,Library,Hostel\n',
    'buses.csv': 'bus_number,route_key\nST-01,north\n',
    'route_points.csv': 'route_key,sequence,latitude,longitude\nnorth,1,12.9,77.5\nnorth,2,13,77.6\n',
    'stops.csv': 'route_key,sequence,name,latitude,longitude\nnorth,1,Library,12.9,77.5\n',
  };
}

test('parses quoted CSV fields and escaped quotes', () => {
  assert.deepEqual(parseCsv('name,description\nNorth,"Library, ""Main"""\n', 'test.csv'), [
    ['name', 'description'],
    ['North', 'Library, "Main"'],
  ]);
});

test('validates route relationships, point ranges, and per-file duplicates', () => {
  assert.equal(validateTransportData(validFiles()).valid, true);
  const files = validFiles();
  files['buses.csv'] += 'st-01,north\n';
  files['route_points.csv'] += 'north,2,91,77.6\n';
  const result = validateTransportData(files);
  assert.equal(result.valid, false);
  assert.ok(result.issues.some((issue) => issue.includes('duplicate bus_number')));
  assert.ok(result.issues.some((issue) => issue.includes('latitude must be between')));
  assert.ok(result.issues.some((issue) => issue.includes('duplicate sequence')));
});

test('rejects unknown route references instead of silently dropping rows', () => {
  const files = validFiles();
  files['buses.csv'] = 'bus_number,route_key\nST-01,missing\n';
  const result = validateTransportData(files);
  assert.equal(result.valid, false);
  assert.ok(result.issues.some((issue) => issue.includes('unknown route_key "missing"')));
});

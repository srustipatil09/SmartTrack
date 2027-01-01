import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { pathToFileURL } from 'node:url';

const schemas = {
  'routes.csv': ['route_key', 'name', 'direction', 'origin', 'destination'],
  'buses.csv': ['bus_number', 'route_key'],
  'route_points.csv': ['route_key', 'sequence', 'latitude', 'longitude'],
  'stops.csv': ['route_key', 'sequence', 'name', 'latitude', 'longitude'],
};

export function parseCsv(text, fileName) {
  const rows = [];
  let row = [];
  let field = '';
  let quoted = false;
  let closedQuote = false;
  for (let index = 0; index < text.length; index += 1) {
    const character = text[index];
    if (quoted) {
      if (character === '"' && text[index + 1] === '"') {
        field += '"';
        index += 1;
      } else if (character === '"') {
        quoted = false;
        closedQuote = true;
      } else {
        field += character;
      }
    } else if (closedQuote && character !== ',' && character !== '\n' && character !== '\r') {
      throw new Error(`${fileName}: unexpected data after a quoted field at character ${index + 1}.`);
    } else if (character === '"' && field.length === 0) {
      quoted = true;
    } else if (character === ',') {
      row.push(field.trim());
      field = '';
      closedQuote = false;
    } else if (character === '\n' || character === '\r') {
      if (character === '\r' && text[index + 1] === '\n') index += 1;
      row.push(field.trim());
      if (row.some((cell) => cell.length > 0)) rows.push(row);
      row = [];
      field = '';
      closedQuote = false;
    } else if (character === '"') {
      throw new Error(`${fileName}: unexpected quote at character ${index + 1}.`);
    } else {
      field += character;
    }
  }
  if (quoted) throw new Error(`${fileName}: unterminated quoted field.`);
  row.push(field.trim());
  if (row.some((cell) => cell.length > 0)) rows.push(row);
  return rows;
}

function readTable(fileName, text, issues) {
  let rows;
  try {
    rows = parseCsv(text, fileName);
  } catch (error) {
    issues.push(error.message);
    return [];
  }
  const expectedHeaders = schemas[fileName];
  const headers = rows[0] ?? [];
  if (
    headers.length !== expectedHeaders.length ||
    expectedHeaders.some((header, index) => headers[index] !== header)
  ) {
    issues.push(`${fileName}: expected headers ${expectedHeaders.join(',')}.`);
    return [];
  }
  return rows.slice(1).map((cells, index) => {
    if (cells.length !== headers.length) {
      issues.push(`${fileName}:${index + 2}: expected ${headers.length} columns.`);
      return null;
    }
    const record = Object.fromEntries(headers.map((header, cell) => [header, cells[cell]]));
    if (Object.values(record).some((value) => value.length === 0)) {
      issues.push(`${fileName}:${index + 2}: required field is empty.`);
      return null;
    }
    return { ...record, sourceRow: index + 2 };
  }).filter(Boolean);
}

function addUnique(lookup, value, message, issues) {
  const normalized = value.trim().toLocaleLowerCase('en-US');
  if (lookup.has(normalized)) {
    issues.push(message);
    return false;
  }
  lookup.add(normalized);
  return true;
}

function parseInteger(value, fileName, row, field, issues) {
  const parsed = Number(value);
  if (!Number.isInteger(parsed) || parsed <= 0) {
    issues.push(`${fileName}:${row}: ${field} must be a positive integer.`);
    return null;
  }
  return parsed;
}

function parseCoordinate(value, minimum, maximum, fileName, row, field, issues) {
  const parsed = Number(value);
  if (!Number.isFinite(parsed) || parsed < minimum || parsed > maximum) {
    issues.push(`${fileName}:${row}: ${field} must be between ${minimum} and ${maximum}.`);
    return null;
  }
  return parsed;
}

export function validateTransportData(files) {
  const issues = [];
  const tables = Object.fromEntries(
    Object.keys(schemas).map((fileName) => [
      fileName,
      readTable(fileName, files[fileName] ?? '', issues),
    ]),
  );
  const routeKeys = new Set();
  const routeNames = new Set();
  const busNumbers = new Set();
  for (const route of tables['routes.csv']) {
    const keyValid = addUnique(
      routeKeys,
      route.route_key,
      `routes.csv:${route.sourceRow}: duplicate route_key "${route.route_key}".`,
      issues,
    );
    if (!keyValid) continue;
    addUnique(
      routeNames,
      `${route.name}\u0000${route.direction}`,
      `routes.csv:${route.sourceRow}: duplicate route name/direction.`,
      issues,
    );
  }
  for (const bus of tables['buses.csv']) {
    addUnique(
      busNumbers,
      bus.bus_number,
      `buses.csv:${bus.sourceRow}: duplicate bus_number "${bus.bus_number}".`,
      issues,
    );
    if (!routeKeys.has(bus.route_key.toLocaleLowerCase('en-US'))) {
      issues.push(`buses.csv:${bus.sourceRow}: unknown route_key "${bus.route_key}".`);
    }
  }

  const geometryByRoute = new Map();
  const pointSequences = new Set();
  for (const point of tables['route_points.csv']) {
    const routeKey = point.route_key.toLocaleLowerCase('en-US');
    if (!routeKeys.has(routeKey)) {
      issues.push(`route_points.csv:${point.sourceRow}: unknown route_key "${point.route_key}".`);
    }
    const sequence = parseInteger(
      point.sequence,
      'route_points.csv',
      point.sourceRow,
      'sequence',
      issues,
    );
    parseCoordinate(point.latitude, -90, 90, 'route_points.csv', point.sourceRow, 'latitude', issues);
    parseCoordinate(point.longitude, -180, 180, 'route_points.csv', point.sourceRow, 'longitude', issues);
    const sequenceKey = `${routeKey}\u0000${sequence ?? point.sequence}`;
    if (!pointSequences.has(sequenceKey)) {
      pointSequences.add(sequenceKey);
      geometryByRoute.set(routeKey, (geometryByRoute.get(routeKey) ?? 0) + 1);
    } else {
      issues.push(`route_points.csv:${point.sourceRow}: duplicate sequence for route "${point.route_key}".`);
    }
    if (sequence === null) geometryByRoute.delete(routeKey);
  }

  const stopSequences = new Set();
  const stopsByRoute = new Map();
  for (const stop of tables['stops.csv']) {
    const routeKey = stop.route_key.toLocaleLowerCase('en-US');
    if (!routeKeys.has(routeKey)) {
      issues.push(`stops.csv:${stop.sourceRow}: unknown route_key "${stop.route_key}".`);
    }
    parseInteger(stop.sequence, 'stops.csv', stop.sourceRow, 'sequence', issues);
    parseCoordinate(stop.latitude, -90, 90, 'stops.csv', stop.sourceRow, 'latitude', issues);
    parseCoordinate(stop.longitude, -180, 180, 'stops.csv', stop.sourceRow, 'longitude', issues);
    const sequenceKey = `${routeKey}\u0000${Number(stop.sequence)}`;
    if (stopSequences.has(sequenceKey)) {
      issues.push(`stops.csv:${stop.sourceRow}: duplicate sequence for route "${stop.route_key}".`);
    } else {
      stopSequences.add(sequenceKey);
      stopsByRoute.set(routeKey, (stopsByRoute.get(routeKey) ?? 0) + 1);
    }
  }
  for (const routeKey of routeKeys) {
    if ((geometryByRoute.get(routeKey) ?? 0) < 2) {
      issues.push(`Route "${routeKey}" must have at least two route points.`);
    }
    if ((stopsByRoute.get(routeKey) ?? 0) < 1) {
      issues.push(`Route "${routeKey}" must have at least one stop.`);
    }
  }
  if (tables['routes.csv'].length === 0) {
    issues.push('routes.csv: at least one route is required.');
  }
  if (tables['buses.csv'].length === 0) {
    issues.push('buses.csv: at least one bus is required.');
  }
  return {
    valid: issues.length === 0,
    issues,
    counts: Object.fromEntries(
      Object.entries(tables).map(([fileName, rows]) => [fileName, rows.length]),
    ),
  };
}

export async function validateDirectory(directory) {
  const files = {};
  const issues = [];
  for (const fileName of Object.keys(schemas)) {
    try {
      files[fileName] = await readFile(path.join(directory, fileName), 'utf8');
    } catch (error) {
      issues.push(`${fileName}: ${error.message}`);
    }
  }
  if (issues.length > 0) {
    return { valid: false, issues, counts: {} };
  }
  return validateTransportData(files);
}

async function main() {
  const directoryArgument = process.argv[2];
  if (!directoryArgument || process.argv.length !== 3) {
    console.error('Usage: node scripts/validate-transport-csv.mjs <csv-directory>');
    process.exitCode = 2;
    return;
  }
  const result = await validateDirectory(path.resolve(directoryArgument));
  if (!result.valid) {
    console.error('Transport CSV validation failed:');
    for (const issue of result.issues) console.error(`- ${issue}`);
    process.exitCode = 1;
    return;
  }
  console.log('Transport CSV files passed local validation (no database writes performed).');
  for (const [fileName, count] of Object.entries(result.counts)) {
    console.log(`${fileName}: ${count} rows`);
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  void main().catch((error) => {
    console.error(`Transport CSV validation failed: ${error.message}`);
    process.exitCode = 1;
  });
}

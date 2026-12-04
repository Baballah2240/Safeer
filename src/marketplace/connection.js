import {countries} from '../countries.js';

const searchFields = ['from', 'to', 'date'];

function connectionLink(id, fromCompany, query, link) {
  const back = new URLSearchParams();
  if (fromCompany) {
    back.set('returnCompany', '1');
  } else {
    for (const field of searchFields) {
      if (query[field]) back.set('search-' + field, query[field]);
    }
  }
  const path = '/trip/' + id;
  return link(back.size ? path + '?' + back : path);
}

function connectionBack(row, fromCompany, params, passengerCount, link) {
  if (fromCompany) return link('/company/' + encodeURIComponent(row.companySlug));

  const back = new URLSearchParams();
  for (const field of searchFields) {
    const value = params.get('search-' + field);
    if (value) back.set(field, value);
  }
  if (passengerCount > 1) back.set('passengers', String(passengerCount));
  return link(back.size ? '/marketplace?' + back : '/marketplace');
}

export function connectionCard(row, fromCompany, query, {t, e, pick, day, link}) {
  const journey = row.connection;
  return `<article class="market-trip">
    <div class="market-trip-main">
      <h3>${e(pick(journey, 'fromName'))} ${t('to')} ${e(pick(journey, 'toName'))}</h3>
      <p>${t('1 bus change')} · ${e(pick(journey, 'transferName'))} · ${e(day(row.date))}</p>
    </div>
    <div class="market-price">
      <a class="primary market-book" href="${e(connectionLink(row.id, fromCompany, query, link))}">${t('View connection')}</a>
    </div>
  </article>`;
}

function borderGuidance(journey, t) {
  const intoEgypt = journey.fromCountry === 'SD' && journey.toCountry === 'EG';
  const intoSudan = journey.fromCountry === 'EG' && journey.toCountry === 'SD';
  if (!intoEgypt && !intoSudan) return '';

  return `<section class="market-card">
    <h2>${t('Border crossing')}</h2>
    <p>${t('Confirm border and entry requirements before departure.')}</p>
    <ul>
      <li><a href="https://www.gov.uk/foreign-travel-advice/sudan/regional-risks">${t('Sudan border travel guidance')}</a></li>
      <li>${intoEgypt
        ? `<a href="https://www.gov.uk/foreign-travel-advice/egypt/entry-requirements">${t('Egypt entry guidance for British passport holders')}</a>`
        : `<a href="https://www.gov.uk/foreign-travel-advice/sudan/entry-requirements">${t('Sudan entry guidance for British passport holders')}</a>`}</li>
    </ul>
    <small>${t('Guidance reviewed')} <bdi>2026-12-04</bdi></small>
  </section>`;
}

export function connectionPage(row, params, passengerCount, {t, e, pick, locale, link}) {
  const journey = row.connection;
  const fromCompany = params.get('returnCompany') === '1';
  const time = (at, timeZone) => e(new Intl.DateTimeFormat(locale(), {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone,
  }).format(new Date(at)));
  const originZone = countries[journey.fromCountry]?.[2] || journey.originTimezone;
  const transferZone = countries[journey.transferCountry]?.[2] || journey.destinationTimezone;
  const destinationZone = countries[journey.toCountry]?.[2] || journey.destinationTimezone;

  return `<div class="market-wrap market-body market-connection">
    <nav aria-label="${t('Connection details')}">
      <a id="market-connection-back" href="${e(connectionBack(row, fromCompany, params, passengerCount, link))}">${fromCompany ? t('Back to company') : t('Back to search results')}</a>
    </nav>
    <h1>${e(pick(journey, 'fromName'))} ${t('to')} ${e(pick(journey, 'toName'))}</h1>
    <p class="market-note">${t('Through-ticket booking is not open yet.')}</p>
    <section class="market-card">
      <h2>${t('First bus')}</h2>
      <p>${e(journey.firstBus || '')} · ${e(pick(journey, 'fromName'))} → ${e(pick(journey, 'transferName'))}</p>
      <p><bdi>${time(journey.departureAt, originZone)}</bdi></p>
    </section>
    <section class="market-card">
      <h2>${t('Bus change')}</h2>
      <p>${t('Meeting point')} · <bdi>${e(journey.meetingPoint)}</bdi></p>
      ${journey.borderCrossing ? `<p>${t('Border crossing')} · <bdi>${e(journey.borderCrossing)}</bdi></p>` : ''}
    </section>
    <section class="market-card">
      <h2>${t('Onward bus')}</h2>
      <p>${e(journey.nextBus || '')} · ${e(pick(journey, 'transferName'))} → ${e(pick(journey, 'toName'))}</p>
      ${journey.onwardCanceled ? `<p class="market-note" role="status">${t('The onward bus was canceled.')}</p>` : `
        <p><bdi>${time(journey.handoverAt, transferZone)}</bdi></p>
        <p>${t('Arrives')} <bdi>${time(journey.arrivalAt, destinationZone)}</bdi></p>
        ${journey.ready ? '' : `<p>${t('The onward trip is awaiting confirmation.')}</p>`}
      `}
    </section>
    ${borderGuidance(journey, t)}
  </div>`;
}

export function connectionFields(trips, today, {t, e, input, routeName}) {
  const eligible = trips.filter(trip =>
    (trip.status === 'draft' || trip.status === 'published') && trip.date >= today);
  const options = eligible.map(trip =>
    `<option value="${e(trip.id)}">${e(routeName(trip))} ${e(trip.date)} ${e(trip.time)}</option>`).join('');

  return `<label><input type="checkbox" name="hasConnection">${t('Will passengers change buses?')}</label>
    <fieldset data-connection-setup hidden disabled>
      <legend>${t('Bus change')}</legend>
      <p>${t('Schedule the onward bus first and choose a single departure date.')}</p>
      <label>${t('Onward trip')}
        <select name="nextTripId" required><option value=""></option>${options}</select>
      </label>
      ${input('meetingPoint', 'Meeting point', 'text', 'maxlength="180"')}
      ${input('minimumMinutes', 'Minimum transfer minutes', 'number', 'min="15" max="720" value="60"')}
      <label>${t('Border crossing')}<input name="borderCrossing" maxlength="100" required></label>
    </fieldset>`;
}

export function bindConnectionFields(dialog) {
  const toggle = dialog.querySelector('[name="hasConnection"]');
  const fields = dialog.querySelector('[data-connection-setup]');
  toggle.onchange = () => {
    fields.hidden = fields.disabled = !toggle.checked;
  };
}

export function connectionFromForm(form) {
  if (!form.has('hasConnection')) return {};

  return {
    connection: {
      nextTripId: form.get('nextTripId'),
      meetingPoint: form.get('meetingPoint'),
      minimumMinutes: Number(form.get('minimumMinutes')),
      borderCrossing: form.get('borderCrossing'),
    },
  };
}

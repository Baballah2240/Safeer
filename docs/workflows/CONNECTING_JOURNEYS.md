# Connecting journeys with a planned bus change

Safeer currently issues a ticket against one trip and one seat allocation. The Sudan-to-Egypt example needs two separately boardable legs grouped under one passenger journey. The current pilot implements scheduling and a public itinerary preview. Through-ticket sales remain closed until both boarding passes have their own seat allocations.

## Scheduling

1. In **Schedule trips**, the operator chooses the origin and final destination, then answers **Will passengers change buses?**
2. If yes, select the connection station and add the two legs. For each leg show the operating company, bus, seat layout, departure and arrival in each stop's local time, and exact boarding point.
3. Record the border crossing, the scheduled transfer window, who handles the handover, and whether passengers move luggage themselves. A border crossing and a meeting point are separate fields.
4. Before publishing, verify that the legs join at the intended handover, capacities are available, the second departure follows scheduled arrival, and the timetable allows the minimum transfer window. Show **1 bus change** on search results and again before the passenger reserves.

## Booking, payment and travel

- Keep the existing ticket for each leg, including its unique boarding code, seat and operating bus. Link both tickets to a journey reference the same device can reopen.
- Separate seat inventories for the buses. Reserve and confirm both together if the same seller settles both. Link them to one journey group without duplicating the payment or counting it twice in reports. The settlement model for two independent sellers needs agreement first.
- Keep both legs visible on one screen. Show which bus boards first, where to meet the next vehicle, and how to contact the operator if the transfer is missed.
- For a changed bus or departure, preserve the passenger details, booking reference, other leg, and verified payment. Revalidate seat availability before reassigning a seat. Issue a new revision for the affected boarding pass and invalidate its previous code in the same transaction. A driver must only accept a current code for that leg.
- Show a clear change notice and the updated pass on the original device when it reconnects. Background push delivery is separate from in-app sync and needs an explicit mobile delivery setup.

## Sudan to Egypt pilot

- The UK FCDO identifies Argeen and Qustul as the two main land crossings. Its advisory describes potential multi-day delays and limited facilities. The operator must confirm current conditions, road access, the handover location and backup arrangements before departure. [UK FCDO regional advisory](https://www.gov.uk/foreign-travel-advice/sudan/regional-risks)
- Egypt announced an entry visa requirement for Sudanese nationals. Passengers should confirm passport, visa and any additional clearance requirements directly with an Egyptian consulate for their nationality, documents and crossing. Do not encode visa-on-arrival or a visa exemption in checkout. [Egypt State Information Service](https://sis.gov.eg/en/media-center/news/egypt-introduces-entry-visa-for-sudanese-citizens-to-regulate-not-restrict-entry/) · [UK FCDO Egypt entry guidance](https://www.gov.uk/foreign-travel-advice/egypt/entry-requirements)
- The U.S. State Department advises against travel to Sudan. A scheduled bus change is no assurance of passage. Show a dated route notice with the operator's contact details. [U.S. State Department Sudan advisory](https://travel.state.gov/en/international-travel/travel-advisories/sudan.html)
- Confirm operator permits and border procedures with the relevant authorities before offering a live service. Give passengers the operator's conditions for luggage handover, missed connections and cancellation. Safeer collects no passenger passport or ID for this workflow. Company-owner identity verification stays in the company onboarding process.

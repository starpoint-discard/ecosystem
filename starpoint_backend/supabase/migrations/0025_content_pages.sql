-- Content for the About, Learn More, Legal, Privacy and Rider Guide pages.
--
-- GENERATED from supabase/content/pages.json by scripts/content.mjs build.
-- Edit the JSON, not this file. The copy lives in the database on purpose,
-- so it can be corrected without a release; the version bump by trigger is
-- what lets the apps notice a change.

insert into public.content_pages (slug, title, body, audience)
values
  ('about_us', 'About Us',
   'In today''s fast-paced world, managing waste effectively is more important than ever. Introducing **Star Point Discard**, the ultimate waste discard application designed to simplify and revolutionize how you handle waste, ensuring a cleaner environment and a more sustainable future.

**Star Point Discard** is a cutting-edge mobile application that connects users with a seamless, efficient, and environmentally responsible waste management service. Whether you''re a homeowner, business owner, or community organizer, Star Point Discard makes it easier to discard waste responsibly without any hassle.

## Key Features

- Convenient Waste Scheduling
- Smart Sorting
- Eco-Friendly Disposal
- Real-Time Tracking
- Rewards and Incentives
- Community Impact
- Easy-to-Use Interface

## Why Choose Star Point Discard?

Star Point Discard is not just another waste management app; it''s a movement towards a greener and more sustainable planet. We believe that by empowering individuals and businesses with the right tools, we can collectively make a significant impact on the environment.

With Star Point Discard, you''re not just discarding waste; you''re contributing to a cleaner, greener future. Join the Star Point Discard community today and be part of the solution to global waste challenges. Together, let''s turn waste into a resource and make the world a better place for future generations.',
   'all'),
  ('learn_more', 'Learn More',
   'Booking a collection takes less than a minute, and you always see the price before you commit.

## How it works

- Pick the waste stream that matches what you are discarding
- Choose a bin size, with a photo of each so you know what you are getting
- Set the place on the map and add a landmark your rider can find
- Choose a time that suits you
- Confirm the quoted price and pay with mobile money or cash on collection

## While you wait

A nearby rider accepts your job and you follow them on the map in real time. You only ever pay for what you booked, and nothing is charged until the collection is confirmed.',
   'all'),
  ('terms', 'Legal and Terms',
   'These terms govern your use of Star Point Discard. By booking a collection you agree to them.

## Your side of the agreement

- Book collections honestly, and present waste that matches the stream you selected
- Keep hazardous material, including chemicals, medical waste and burning or smouldering items, out of household collections
- Make the collection point safe and reachable for your rider at the time you chose
- Pay the price quoted at booking, by the method you selected

## Our side of the agreement

- Collect what you have booked, at or around the time you chose
- Handle your waste responsibly and dispose of it through licensed channels
- Charge only the price quoted at the time of booking, with no hidden fees
- Tell you promptly if a collection cannot go ahead, and not charge you for it

## Cancellations

You may cancel a booking that has not yet been accepted by a rider at no cost. Once a rider is on the way, a cancellation may incur a call-out fee, which is shown before you confirm the cancellation.

## Changes to these terms

We may update these terms as the service grows. The effective date shown above tells you when they last changed, and continued use of the app means you accept the current version.',
   'all'),
  ('privacy', 'Security and Privacy Policy',
   'Your privacy matters to us. This policy explains what we collect, why, and who can see it.

## What we collect

- Who you are: your name, phone number and email address
- Where to collect from: the addresses you save and the location you pin
- How you pay: your mobile money number, held securely and never shown to riders
- How you use the app: bookings, collections and support messages

## How we use it

- To match you with a nearby rider and let you track them in real time
- To quote and charge the correct price for a collection
- To keep a record of your collections so you can see your history
- To reach you about a booking, a payment or a support request

## Who can see your information

Your location is shared with your rider only while a job is active, and stops being shared the moment it is complete. Your mobile money number is never shown to riders or to our operations team. We never sell your personal information to anyone.

## Your choices

You can review and update your saved addresses and details at any time in the app. You can ask us to delete your account and the personal data attached to it, subject to any records we are required by law to keep.',
   'all'),
  ('rider_guide', 'Rider Guide',
   'Welcome to the Star Point Discard rider community. This guide covers the basics of working a shift.

## Getting started

- Go online from your home screen to start receiving job offers
- Make sure your location is on, so jobs near you can find you
- Keep your documents up to date in your profile

## Working a job

- Accept one job at a time, so you can give each collection your full attention
- Follow the route to the customer and keep them updated by staying on the map
- Confirm collection only once the work is actually done

## Getting paid

Your earnings appear immediately after each completed job. You can request a payout to mobile money once your balance is approved, and track every payout in the Earnings tab.

## Staying safe

- Do not handle hazardous waste that was not declared; report it instead
- Lift safely, and ask the customer for help with anything beyond your vehicle
- Contact support straight away if a collection does not feel right',
   'rider')
on conflict (slug) do update
  set title = excluded.title,
      body = excluded.body,
      audience = excluded.audience,
      is_published = true,
      version = public.content_pages.version + 1;

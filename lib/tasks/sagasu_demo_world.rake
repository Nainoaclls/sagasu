namespace :sagasu do
  desc "Add the made-up suppliers of the demo set (120, around the world, marked Demo). Safe to run twice."
  task demo_world: :environment do
    result = DemoWorld.load!
    puts "Demo suppliers: #{result.created} added, #{result.existing} already there; " \
         "#{result.reviews} demo reviews added."
  end

  desc "Remove the made-up suppliers of the demo set and their reviews (those on a project's bidder list are kept)."
  task demo_world_remove: :environment do
    result = DemoWorld.remove!
    puts "Demo suppliers: #{result.removed} removed, #{result.kept} kept (used on a project)."
  end
end

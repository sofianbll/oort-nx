#!/usr/bin/env ruby
# Compare the executable jobs before and after a workflow split, on one source checkout.

require 'open3'
require 'yaml'

def git(*args)
  out, status = Open3.capture2('git', *args)
  abort "git #{args.join(' ')} failed" unless status.success?
  out
end

def jobs(source)
  YAML.safe_load(source, aliases: true).fetch('jobs')
end

def workload(jobs)
  jobs.reject { |id, job| %w[areas verdict].include?(id) || job.key?('uses') }.transform_values do |job|
    job = Marshal.load(Marshal.dump(job))
    # Routing moves to the callers. Intra-suite ordering and all executable fields still count.
    job.delete('if')
    needs = Array(job.delete('needs')) - %w[areas checks]
    job['needs'] = needs.sort unless needs.empty? || job.key?('uses')
    if job['strategy']
      job['strategy'] = YAML.safe_load(YAML.dump(job['strategy']).gsub('inputs.catalog_batches', 'needs.areas.outputs.catalog_batches'))
    end
    # The full candidate additionally applies the existing first-parent debt comparison.
    if job['name'] == 'Rules'
      job.fetch('steps').each do |step|
        step['run']&.sub!(' || [ "${{ inputs.complete }}" = true ]', '')
      end
    end
    job
  end
end

abort 'Usage: ruby scripts/ci_inventory.rb OLD_REF [NEW_REF]' unless (1..2).cover?(ARGV.size)
old_ref, new_ref = ARGV
old_entry = jobs(git('show', "#{old_ref}:.github/workflows/ci.yml"))
before = workload(old_entry)
read_workflow = ->(file) { jobs(new_ref ? git('show', "#{new_ref}:#{file}") : File.read(file)) }
targeted = read_workflow.call('.github/workflows/ci.yml')
complete = read_workflow.call('.github/workflows/ci-complete.yml')
if old_entry.key?('release-mac')
  abort 'The Mac package workflow changed' unless targeted.dig('release-mac', 'uses') == old_entry.dig('release-mac', 'uses')
end
callers = [targeted, complete].map { |entry| entry.except('release-mac').values.map { |job| job['uses'] }.compact.sort }
abort 'The targeted and complete runs must call the same suites' unless callers[0] == callers[1]

after = workload(targeted)
callers[1].each do |file|
  abort "Expected an in-repo reusable workflow, got #{file}" unless file.match?(%r{\A\./\.github/workflows/[\w-]+\.yml\z})

  workload(read_workflow.call(file.delete_prefix('./'))).each do |id, job|
    abort "Job duplicated: #{id}" if after.key?(id)

    after[id] = job
  end
end
abort 'The old or new inventory is empty' if before.empty? || after.empty?

same = 0
differences = 0
(before.keys | after.keys).sort.each do |id|
  if before[id] == after[id]
    puts "same\t#{id}\t#{before.fetch(id).fetch('name')}"
    same += 1
  else
    puts "DIFF\t#{id}"
    puts "old: #{before[id] ? YAML.dump(before[id]) : 'missing'}"
    puts "new: #{after[id] ? YAML.dump(after[id]) : 'missing'}"
    differences += 1
  end
end
puts "#{same} unchanged / #{before.size} old executable job definitions; #{differences} differences."
puts 'Routing predicates and hosted results are checked separately, not inferred from this inventory.'
exit(differences.zero? ? 0 : 1)

# frozen_string_literal: true

module ProjectSearch
  # Whenever a PackageManager::Base platform is removed, it's easier for now to
  # just add it to this list, until the records/indices are cleared out of that platform.
  # NB these are the casings from the database, which sometimes don't match the PackageManager::Base
  # formatted_name casings, e.g. Pypi vs PyPI
  REMOVED_PLATFORMS = %w[Sublime Wordpress Atom PlatformIO Shards Emacs Jam].freeze

  extend ActiveSupport::Concern

  included do
    include Elasticsearch::Model

    index_name "projects-#{Rails.env}"

    settings index: { number_of_shards: 3, number_of_replicas: 1 } do
      mapping do
        indexes :name, type: "string", analyzer: "snowball", boost: 6
        indexes :exact_name, type: "string", index: :not_analyzed, boost: 2
        indexes :extra_searchable_names, type: "string", index: :not_analyzed, boost: 2

        indexes :description, type: "string", analyzer: "snowball"
        indexes :homepage, type: "string"
        indexes :repository_url, type: "string"
        indexes :repo_name, type: "string"
        indexes :latest_release_number, type: "string", analyzer: "keyword"
        indexes :keywords_array, type: "string", analyzer: "keyword"
        indexes :language, type: "string", analyzer: "keyword"
        indexes :normalized_licenses, type: "string", analyzer: "keyword"
        indexes :platform, type: "string", analyzer: "keyword"
        indexes :status, type: "string", index: :not_analyzed

        indexes :created_at, type: "date"
        indexes :updated_at, type: "date"
        indexes :latest_release_published_at, type: "date"

        indexes :rank, type: "integer"
        indexes :stars, type: "integer"
        indexes :dependents_count, type: "integer"
        indexes :dependent_repos_count, type: "integer"
        indexes :contributions_count, type: "integer"
      end
    end

    after_commit -> { __elasticsearch__.index_document if previous_changes.any? }, on: %i[create update], prepend: true
    after_commit lambda {
      begin
        __elasticsearch__.delete_document
      rescue StandardError
        nil
      end
    }, on: :destroy

    def as_indexed_json(_options = {})
      as_json(methods: %i[stars repo_name exact_name extra_searchable_names contributions_count dependent_repos_count]).merge(keywords_array: keywords)
    end

    def dependent_repos_count
      read_attribute(:dependent_repos_count) || 0
    end

    def exact_name
      name
    end

    def extra_searchable_names
      case platform
      when "Maven"
        name.split(":")
      when "Clojars"
        name.split("/")
      else
        []
      end
    end

    def marshal_dump
      instance_variables.reject { |m| m == :__elasticsearch__ }.each_with_object({}) do |attr, vars|
        vars[attr] = instance_variable_get(attr)
      end
    end

    def marshal_load(hash)
      hash.each do |attr, value|
        instance_variable_set(attr, value)
      end
    end
  end
end

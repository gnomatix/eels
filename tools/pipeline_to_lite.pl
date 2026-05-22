#!/usr/bin/env perl
use strict;
use warnings;
use JSON;

use File::Basename;

my $input = shift or die "Usage: $0 <pipeline.json>\n";
my $data = do { open my $fh, "<", $input or die "$!"; local $/; decode_json(<$fh>) };

my $name = $data->{name} || basename($input, '.json');
print "# $name\n";

if ($data->{structure} && node_to_lite($data->{structure}, 0) !~ /^(\s*\(\s*\)\s*|\s*)$/) {
    # Unwrap top-level container (type=instance or bare serial wrapper)
    my $structure = $data->{structure};
    while ($structure->{children}
           && @{$structure->{children}} == 1
           && ref($structure->{children}[0]) eq 'HASH'
           && $structure->{children}[0]{children}
           && ($structure->{type} || '') ne 'parallel') {
        $structure = $structure->{children}[0];
    }
    print node_to_lite($structure, 0), "\n";
} elsif ($data->{components} && ref($data->{components}) eq 'ARRAY' && @{$data->{components}} > 0) {
    # It might be an array of component names, so generate a simple serial list
    my @components;
    for my $c (@{$data->{components}}) {
        if (!ref($c)) {
            push @components, $c;
        } elsif (ref($c) eq 'HASH' && $c->{component}) {
            push @components, $c->{component} . ($c->{token} ? "." . $c->{token} : "");
        }
    }
    print "(\n";
    for my $c (@components) {
        print "    <$c>,\n";
    }
    print ")\n";
} elsif ($data->{component_configs} && ref($data->{component_configs}) eq 'HASH' && keys %{$data->{component_configs}} > 0) {
    # Last resort fallback to component_configs keys if structure/components are empty
    my @components = sort keys %{$data->{component_configs}};
    print "(\n";
    for my $c (@components) {
        print "    <$c>,\n";
    }
    print ")\n";
} elsif ($data->{pipeline_config} && ref($data->{pipeline_config}) eq 'HASH') {
    # Final fallback
    my @components = sort grep { $_ ne 'global' && $_ ne 'global_user_config' } keys %{$data->{pipeline_config}};
    if (@components) {
        print "(\n";
        for my $c (@components) {
            # replace space with dot for standard format
            $c =~ s/ /./g;
            print "    <$c>,\n";
        }
        print ")\n";
    } else {
        print "()\n";
    }
} else {
    print "()\n";
}

sub node_to_lite {
    my ($node, $depth) = @_;
    my $indent = "    " x $depth;
    
    if ($node->{type} && $node->{type} eq 'component') {
        return "${indent}<$node->{id}>";
    }
    
    my $children = $node->{children} || [];
    return "" unless @$children;
    
    # Trim unnecessary nesting: serial with single serial child, or parallel with single parallel child
    while (@$children == 1 
           && ref($children->[0]) eq 'HASH' 
           && ($children->[0]{type} || '') eq ($node->{type} || '')
           && $children->[0]{children}) {
        $children = $children->[0]{children};
    }
    
    # Determine bracket type from node type
    my $open  = '(';
    my $close = ')';
    if ($node->{type} && $node->{type} eq 'parallel') {
        $open  = '{';
        $close = '}';
    }
    
    my @parts;
    for my $child (@$children) {
        my $part = node_to_lite($child, $depth + 1);
        push @parts, $part if $part ne "";
    }
    
    return "" unless @parts;
    return "${indent}${open}\n" . join(",\n", @parts) . "\n${indent}${close}";
}
